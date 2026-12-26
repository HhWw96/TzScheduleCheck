// Convert already computed TzScheduleCheck findings to a portable HTML file.
// No timezone conversion or conflict classification happens in the browser.
import {readFileSync, writeFileSync} from 'node:fs'
import {fileURLToPath} from 'node:url'
import {resolve, extname} from 'node:path'

const fromHere = path => fileURLToPath(new URL(path,import.meta.url))
const demo = [
  ['vancouver-control','01  原始日程','温哥华 · 模拟预约'],
  ['vancouver-conflict','02  加入占用','温哥华 · 模拟预约'],
  ['vancouver-fixed','03  改期复检','温哥华 · 模拟预约'],
  ['pycon-us-2025-tutorials','公开日程','PyCon US 2025 · 公开教程'],
  ['dst','待确认','纽约 · 模拟预约'],
  ['chile','时区迁移','智利 · 模拟预约'],
  ['paraguay','混合排程','巴拉圭 · 模拟预约']
]
function load(path,label,source){
  const r=JSON.parse(readFileSync(path,'utf8'))
  if(r.schema_version!==1 || !r.summary || !Array.isArray(r.events) ||
     !Array.isArray(r.new_conflicts) || typeof r.complete!=='boolean' ||
     ![0,1,2].includes(r.exit_code) || !r.old?.release || !r.new?.release ||
     r.summary.events!==r.events.length || r.new_conflicts.length!==r.summary.introduced_conflicts ||
     !Number.isInteger(r.summary.changed_events) || !Number.isInteger(r.summary.unresolved_events) ||
     (r.complete && (r.summary.truncated || r.summary.unresolved_events>0)) ||
     r.exit_code!==(!r.complete ? 2 : r.new_conflicts.length ? 1 : 0))
    throw new Error('Expected a consistent TzScheduleCheck v0.0.6+ JSON report with a summary')
  const impact=new Map((r.affected_events??[]).map(a=>[a.event_id,a]))
  if (r.affected_events && (impact.size!==r.affected_events.length ||
      r.affected_events.filter(a=>a.time_changed).length!==r.summary.changed_events ||
      r.affected_events.filter(a=>a.needs_review).length!==r.summary.unresolved_events ||
      r.affected_events.reduce((n,a)=>n+a.new_conflict_count,0)!==2*r.new_conflicts.length))
    throw new Error('Inconsistent affected bookings')
  return {label,source,hasImpact:Array.isArray(r.affected_events),version:r.tool_version,old:r.old.release,next:r.new.release,exit:r.exit_code,
    digest:r.workload_sha256,summary:r.summary,events:r.events.map(e=>({
      id:e.event_id,resource:e.resource_id,zone:e.tzid,anchor:e.anchor,
      old:e.old.interval,next:e.new.interval,impact:impact.get(e.event_id),
      issues:[e.old,e.new].map((s,i)=>s.problem && [i,s.problem.code,
          s.problem.code.startsWith('end_')?s.utc_end_candidates:s.utc_candidates]).filter(Boolean)
    })),pairs:r.new_conflicts.map(c=>({ids:c.event_ids,resource:c.resource_id,...c.new_overlap}))}
}
const [input,output,reportDir,...rest]=process.argv.slice(2)
if(!input || !output || (reportDir && input!=='--demo') || rest.length || (output!=='-' && extname(output).toLowerCase()!=='.html') || resolve(input)===resolve(output))
  throw new Error('Usage: node scripts/report.mjs --demo|result.json report.html')
const reports=input==='--demo' ? demo.map(([name,title,source])=>load(resolve(reportDir || fromHere('../verification'),name+'.json'),title,source))
  : [load(input,'导入结果','本地 JSON · 用户提供')]
if(input==='--demo'){
  const publicReport=reports.find(r=>r.source.startsWith('PyCon'))
  const evidence=JSON.parse(readFileSync(fromHere('public-evidence.json'),'utf8'))
  if(publicReport.summary.baseline_checks_matched!==evidence.pycon.old_intervals_matched ||
     publicReport.summary.events!==evidence.pycon.included ||
     evidence.ubc.included!==2 || evidence.ubc.source_old_utc_count!==0 ||
     evidence.ubc.new_conflicts!==0 || evidence.ubc.changed!==1 ||
     JSON.stringify(evidence.ubc.start_shifts_seconds)!=='[0,-3600]' ||
     JSON.stringify(evidence.ubc.utc_date_changed)!=='[false,true]')
    throw new Error('Public observation receipt differs from the reviewed findings')
  publicReport.evidence=evidence
}
const template=readFileSync(fromHere('timeline.html'),'utf8')
const data=JSON.stringify(reports).replace(/</g,'\\u003c').replace(/>/g,'\\u003e').replace(/&/g,'\\u0026')
const html=template.replace('/*REPORT_DATA*/null',()=>data)
if(output==='-')process.stdout.write(html)
else {
  writeFileSync(output,html)
  console.log('Offline report:',output,'('+reports.length+' scenarios)')
}
