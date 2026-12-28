// Keep the browser and command-line fixtures identical, including their input digests.
import { readFileSync, writeFileSync } from 'node:fs'
import { createHash } from 'node:crypto'
import { runInNewContext } from 'node:vm'
import assert from 'node:assert/strict'

const file = name => new URL('../' + name, import.meta.url)
const read = name => readFileSync(file(name))
const text = name => read(name).toString('utf8')
const b64 = name => read(name).toString('base64')
const cases = ['original', 'moved', 'cancelled', 'unmatched']
const source = {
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
const version = outputs[0].version
const html = text('scripts/site.html').replaceAll('@@VERSION@@', version)
  .replace('/*BUNDLE*/', () => engine.replace(/<\/script/gi, '<\\/script'))
  .replace('/*SESSION*/', () => 'const play = (' + player.toString() + ')(' +
    JSON.stringify(source) + ', globalThis.runCalendar)')
assert(!html.includes('/*BUNDLE*/') && !html.includes('/*SESSION*/'))
writeFileSync(file('dist/index.html'), html)
console.log(JSON.stringify({
  version, cases: cases.length, times: 13,
  result_sha256: createHash('sha256').update(JSON.stringify(outputs)).digest('hex')
}))
