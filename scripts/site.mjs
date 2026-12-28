// Keep the browser and command-line fixtures identical, including their input digests.
import { readFileSync, writeFileSync } from 'node:fs'
import { execFileSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'
import { createHash } from 'node:crypto'
import { runInNewContext } from 'node:vm'
import assert from 'node:assert/strict'

const file = name => new URL('../' + name, import.meta.url)
const read = name => readFileSync(file(name))
const text = name => read(name).toString('utf8')
const b64 = name => read(name).toString('base64')
const cases = ['original', 'moved', 'cancelled', 'unmatched']
const source = {
  display: JSON.parse(text('scripts/display_cases.json')),
  calendars: Object.fromEntries(cases.map(k => [k, b64('scripts/calendar/weekly/' + k + '.ics')])),
  inputs: ['scripts/calendar/rooms.json',
    ...['2026a','2026b'].map(v => 'examples/tzdb/' + v + '/manifest.json'),
    ...['2026a','2026b'].map(v => 'examples/tzdb/' + v + '/zones/America/Vancouver')
  ].map(b64)
}

// This function runs unchanged in both Node and the static page.
function player(data, engine) {
  const bytes = s => Uint8Array.from(atob(s), ch => ch.charCodeAt(0))
  const inputs = data.inputs.map(bytes)
  return (scenario, time = '17:00') => {
    let ics = bytes(data.calendars[scenario])
    if (scenario === 'moved') {
      if (!/^(1[5-7]:(00|15|30|45)|18:00)$/.test(time)) throw Error('Invalid demo time')
      const original = new TextDecoder().decode(ics)
      const moved = original.replace('20261109T170000', '20261109T' + time.replace(':', '') + '00')
      ics = new TextEncoder().encode(moved)
    }
    const audit = JSON.parse(engine(ics, ...inputs))
    if (!audit.report || audit.error) throw Error(audit.error || 'Missing audit')
    return { ics, audit }
  }
}
// Bind both the public points and the user-provided files to the embedded
// snapshots. The browser never consults the local timezone or sends data.
function bind(data, display, calendar) {
  const inputs = data.inputs.slice(1).map(s => Uint8Array.from(atob(s), ch => ch.charCodeAt(0)))
  const mapping = location => JSON.stringify({[location]:'room-1'})
  return {
    mapping,
    points: data.display.points,
    point: utc => JSON.parse(display(utc, ...inputs)),
    file: (bytes, location) => {
      const rooms = new TextEncoder().encode(mapping(location))
      return JSON.parse(calendar(bytes, rooms, ...inputs))
    }
  }
}
const engine = text('dist/browser.js')
const sandbox = { TextDecoder, TextEncoder }
runInNewContext(engine, sandbox, { timeout: 5000 })
const play = player(source, sandbox.runCalendar)
const outputs = []
for (const name of cases) {
  const { audit } = play(name)
  const record = JSON.parse(text('scripts/calendar/replays/' + name + '.json'))
  assert.deepEqual(audit, record)
  outputs.push(audit)
}
for (let step = 0; step <= 12; step++) {
  const minutes = 900 + step * 15
  const time = Math.floor(minutes / 60) + ':' + String(minutes % 60).padStart(2, '0')
  const { audit } = play('moved', time)
  // Candidate 23:30–23:45 UTC corresponds to 16:30–16:45 in Vancouver.
  // The old snapshot placed that same hold at 15:30–15:45.
  const overlap = start => minutes < start + 15 && minutes + 60 > start
  const expected = overlap(990) && !overlap(930)
  assert.equal(audit.exit_code, expected ? 1 : 0)
  assert.equal(audit.report.new_conflicts.length, Number(expected))
  if (expected) assert.equal(audit.report.new_conflicts[0].new_overlap.duration_seconds, 900)
  outputs.push(audit)
}
const bridge = bind(source, sandbox.compareInstant, sandbox.runCalendar)
assert.equal(bridge.points.length, 9)
for (const row of bridge.points) {
  const point = bridge.point(row.utc)
  const cli = JSON.parse(execFileSync(process.execPath, [
    'dist/tzschedule.js', 'display', '--old', 'examples/tzdb/2026a', '--new', 'examples/tzdb/2026b',
    '--zone', 'America/Vancouver', '--utc', row.utc
  ], { cwd: fileURLToPath(file('.')), timeout: 15000 }))
  assert.deepEqual(point, cli)
  assert.equal(point.before.wall_time, row.before)
  assert.equal(point.after.wall_time, row.after)
  outputs.push(point)
}
for (const bad of ['2026-02-29T09:00:00Z', '2026-11-01T20:00:00', '2100-01-01T00:00:00Z']) {
  assert.equal(bridge.point(bad).exit_code, 2)
}
for (const name of cases) {
  const {ics, audit} = play(name)
  const actual = bridge.file(ics, 'Lab')
  assert.equal(actual.exit_code, audit.exit_code)
  assert.deepEqual(actual.audit, audit.audit)
  assert.equal(actual.report.new_conflicts.length, audit.report.new_conflicts.length)
  assert.equal(bridge.file(ics, 'Wrong').exit_code, 2)
}
const version = outputs[0].version
const html = text('scripts/site.html').replaceAll('@@VERSION@@', version)
  .replace('/*BUNDLE*/', () => engine.replace(/<\/script/gi, '<\\/script'))
  .replace('/*SESSION*/', () => 'const snapshots = ' + JSON.stringify(source).replaceAll('<', '\\u003c') +
    '\nconst play = (' + player.toString() + ')(snapshots, globalThis.runCalendar)' +
    '\nconst tools = (' + bind.toString() + ')(snapshots, globalThis.compareInstant, globalThis.runCalendar)')
assert(!html.includes('/*BUNDLE*/') && !html.includes('/*SESSION*/'))
writeFileSync(file('dist/index.html'), html)
console.log(JSON.stringify({
  version, cases: cases.length, times: 13, points: bridge.points.length, file_cases: 4,
  result_sha256: createHash('sha256').update(JSON.stringify(outputs)).digest('hex')
}))
