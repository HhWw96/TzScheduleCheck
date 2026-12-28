// A portable, offline verification entrypoint for the unmodified runtime.
import assert from 'node:assert/strict'
import {readFileSync,existsSync} from 'node:fs'
import {createHash} from 'node:crypto'
import {join,resolve,relative,isAbsolute} from 'node:path'
import {spawnSync} from 'node:child_process'
import {fileURLToPath} from 'node:url'

const root=fileURLToPath(new URL('../',import.meta.url))
const file=name=>readFileSync(join(root,name))
const sha=body=>createHash('sha256').update(body).digest('hex')
const recorded=JSON.parse(file('verification/acceptance.json'))
const results={version:recorded.tool_version,files_verified:0,checks:[],report_matches:false}
const jsonMode=process.argv[2]==='--json'
function run(args,code=0,raw=false) {
  const p=spawnSync(process.execPath,args,{cwd:root,encoding:'utf8',timeout:30000,maxBuffer:32*1024*1024})
  if(p.error)throw p.error
  assert.equal(p.status,code,args.join(' ')+'\n'+p.stderr)
  assert.equal(p.stderr,'')
  return raw ? p.stdout : p.stdout.trim()
}
function review() {
  const source=existsSync(join(root,'moon.mod'))
  if(!source || existsSync(join(root,'SHA256SUMS.txt'))){
    assert(existsSync(join(root,'SHA256SUMS.txt')),'Missing runtime SHA256SUMS.txt')
    const names=new Set()
    for(const line of file('SHA256SUMS.txt').toString().trimEnd().split(/\r?\n/)){
      const [,hash,name]=/^([0-9a-f]{64})  (.+)$/.exec(line)??[]
      assert(name && !names.has(name) && !isAbsolute(name) && !relative(root,resolve(root,name)).startsWith('..'))
      assert.equal(sha(file(name)),hash,'file differs: '+name)
      names.add(name)
    }
    const required=source ? ['moon.mod','scripts/review.mjs'] :
      ['dist/tzschedule.js','dist/calendar.js','dist/index.html','dist/review.html','verification/acceptance.json','scripts/review.mjs','scripts/report.mjs','scripts/timeline.html']
    for(const key of required)assert(names.has(key),'Missing manifest entry: '+key)
    results.files_verified=names.size
  }
  if(source) {
    const built=JSON.parse(file('dist/build.json'))
    for(const name of ['tzschedule','calendar','browser']){
      assert.equal(sha(file('dist/'+name+'.js')),built[name],'changed since source build: '+name)
    }
  }else{
    assert.equal(sha(file('dist/tzschedule.js')),recorded.cli_sha256)
  }
  const version=run(['dist/tzschedule.js','--version'])
  assert.equal(version,'TzScheduleCheck v'+recorded.tool_version)
  if(!jsonMode) console.log(version, results.files_verified ?
    '· verified manifest files: '+results.files_verified : '· source checkout (no archive manifest)')
  const evidence=JSON.parse(file('scripts/public-evidence.json'))
  assert.deepEqual(evidence.ubc.start_shifts_seconds,[0,-3600])
  assert.deepEqual(evidence.ubc.utc_date_changed,[false,true])
  assert.equal(evidence.ubc.source_old_utc_count,0)
  assert.equal(evidence.ubc.new_conflicts,0)
  assert.equal(evidence.pycon.old_intervals_matched,24)
  results.public_record={observed_utc:evidence.observed_utc,
    matched_utc:evidence.pycon.old_intervals_matched,modeled_changes:evidence.ubc.changed}
  if(!jsonMode) console.log('Recorded evidence (offline): 24 observed UTC matches, 1 modeled shift, 0 new pairs')
  const cases=[
    ['vancouver-control','2026a','2026b',0,0],
    ['vancouver-conflict','2026a','2026b',1,1],
    ['vancouver-fixed','2026a','2026b',0,0],
    ['pycon-us-2025-tutorials','2024b','2025a',0,0],
    ['pycon-us-2025-tutorials-csv','2024b','2025a',0,0],
    ['dst','2024b','2025a',2,0],
    ['chile','chile-2025a','chile-2025b',1,1],
    ['paraguay','2024b','2025a',1,1],
  ]
  for(const [name,before,after,exit,conflicts] of cases){
    const csv=name.endsWith('-csv')
    const work='examples/'+(csv?name.slice(0,-4)+'.csv':name+'.json')
    const args=['dist/tzschedule.js','check','--old','examples/tzdb/'+before,'--new','examples/tzdb/'+after,
      '--workload',work,'--format','json']
    if(csv)args.push('--input-format','csv')
    const result=JSON.parse(run(args,exit))
    assert.deepEqual(result,JSON.parse(file('verification/'+name+'.json')))
    assert.equal(result.workload_sha256,sha(file(work)))
    assert.equal(result.exit_code,exit)
    assert.equal(result.complete,exit!==2)
    assert.equal(result.new_conflicts.length,conflicts)
    if(conflicts)assert.equal(result.new_conflicts[0].new_overlap.duration_seconds,900)
    if(name.startsWith('pycon'))assert.equal(result.summary.baseline_checks_matched,24)
    if(name.startsWith('vancouver'))assert.equal(result.summary.changed_events,2)
    if(name==='dst')assert.equal(result.summary.unresolved_events,2)
    const affected=result.affected_events.length
    if(name==='vancouver-conflict'){
      assert.equal(affected,3)
      assert.deepEqual(result.new_conflicts[0].event_ids,['local-a','simulated-utc'])
    }
    if(name==='vancouver-fixed')assert.equal(affected,2)
    if(name.startsWith('pycon'))assert.equal(affected,0)
    if(name==='dst')assert.equal(affected,2)
    results.checks.push({name,exit,complete:result.complete,conflicts,affected,changed:result.summary.changed_events})
    if(!jsonMode) console.log('OK',name,'exit',exit,'new pairs',conflicts)
  }
  const checks=JSON.parse(file('scripts/calendar/replays/checks.json'))
  assert.equal(checks.version,recorded.tool_version)
  assert.equal(checks.fosdem.included,1079)
  assert.equal(checks.w3c.cancelled,2)
  assert.equal(checks.weekly.duplicate_detected,true)
  results.calendar=[]
  for(const [key,exit,conflicts,total] of [
    ['original',1,1,4],['cancelled',0,0,3],['moved',0,0,4],['unmatched',2,1,4]
  ]){
    const path='scripts/calendar/weekly/'+key+'.ics'
    const actual=JSON.parse(run(['dist/calendar.js',path,'scripts/calendar/rooms.json',
      'examples/tzdb/2026a','examples/tzdb/2026b'],exit))
    assert.deepEqual(actual,JSON.parse(file('scripts/calendar/replays/'+key+'.json')))
    assert.equal(actual.calendar_sha256,sha(file(path)))
    assert.equal(actual.included,total)
    assert.equal(actual.exit_code,exit)
    assert.equal(actual.report.new_conflicts.length,conflicts)
    assert.equal(actual.complete,exit!==2)
    assert.equal(actual.issues.length,exit===2?1:0)
    if(conflicts)assert.equal(actual.report.new_conflicts[0].new_overlap.duration_seconds,900)
    results.calendar.push({name:key,exit,conflicts,total})
    if(!jsonMode)console.log('Weekly',key,'exit',exit,'new pairs',conflicts)
  }
  const generated=run(['scripts/report.mjs','--demo','-'],0,true)
  results.report_sha256=sha(file('dist/review.html'))
  assert.equal(sha(generated),results.report_sha256,'Offline report differs')
  results.report_matches=true
  if(jsonMode)console.log(JSON.stringify(results))
  else console.log('8/8 cases verified. 4/4 calendar replays matched. Offline timeline reproduced. Open dist/review.html.')
}
try{review()}catch(err){console.error('Verification failed:',String(err.message).slice(0,1000));process.exitCode=1}
