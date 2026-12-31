// Research-only report from exact paired all.json. No browser/network.
'use strict';
const fs=require('node:fs');
const assert=require('node:assert/strict');
const path=require('node:path');
const reports=JSON.parse(fs.readFileSync(process.argv[2],'utf8'));
const baseline=process.argv[3]||'6.2.0';
const labels=[...new Set(reports.map(r=>r.label))];
assert(labels.includes(baseline),'Missing baseline');
const metrics=['renderer_cpu_ms_per_draw_frame','gpu_cpu_ms_per_draw_frame','combined_cpu_ms_per_draw_frame'];
const extras=['frames','combined_cpu_ms_per_second','draw_fps','raf_interval_p95_ms','first_draw_after_pointer_p95_ms'];
const stats=list=>{
 const a=list.filter(x=>typeof x==='number'&&Number.isFinite(x)).sort((x,y)=>x-y);
 if(!a.length)return null;
 const m=a.length%2?a[Math.floor(a.length/2)]:(a[a.length/2-1]+a[a.length/2])/2;
 return {n:a.length,median:m,min:a[0],max:a.at(-1),spread:m?(a.at(-1)-a[0])/Math.abs(m):null};
};
const scenarioSet=[...new Set(reports.flatMap(r=>r.rows.map(x=>x.scenario)))];
const summary={baseline,labels,method:'same-run paired medians, draw-task groups, process CPU proxy; no physical FPS/GPU/thermal claim',scenarios:{},issues:[]};
for(const s of scenarioSet){
 const groups={};
 for(const label of labels){
  const runs=reports.filter(r=>r.label===label);
  const rows=runs.map(r=>r.rows.find(x=>x.scenario===s)).filter(Boolean);
  groups[label]={runs:runs.length,rows:rows.length,stable:runs.every(r=>s==='idle home'?r.idle_home_stable:(s==='idle house'||s==='idle card')?r.idle_house_stable:s==='idle map'?r.idle_map_stable:s==='idle selected map'?r.idle_sheet_stable:s==='idle photo viewer'?r.idle_photo_stable:s==='idle search unfocused'?r.idle_search_closed_stable:true)};
  for(const k of [...metrics,...extras])groups[label][k]=stats(rows.map(r=>r[k]));
  groups[label].idleZero=rows.length===runs.length&&rows.every(r=>r.frames===0);
  groups[label].auth=runs.every(r=>r.auth);
  groups[label].mutations=runs.flatMap(r=>r.mutations);
  groups[label].unlistedBlocked=runs.flatMap(r=>r.blocked);
 }
 const cmp={};
 for(const label of labels.filter(x=>x!==baseline)){
  const b=groups[baseline],c=groups[label],idle=s.startsWith('idle');
  const valid=b.rows===b.runs&&c.rows===c.runs&&b.runs>=2&&c.runs>=2&&b.auth&&c.auth&&!b.mutations.length&&!c.mutations.length&&!b.unlistedBlocked.length&&!c.unlistedBlocked.length;
  const deltas={};let noisy=false,missing=false,exceeded=false;
  if(!idle)for(const k of metrics){
   const x=b[k],y=c[k];
   if(!x||!y||!x.median||x.n<2||y.n<2){missing=true;continue;}
   const ratio=(y.median/x.median-1)*100;
   deltas[k]={change_pct:ratio,base_range:[x.min,x.max],candidate_range:[y.min,y.max],base_median:x.median,candidate_median:y.median};
   if((x.spread??1)>0.15||(y.spread??1)>0.15)noisy=true;
   const br=reports.filter(r=>r.label===baseline).map(r=>r.rows.find(q=>q.scenario===s)?.[k]);
   const cr=reports.filter(r=>r.label===label).map(r=>r.rows.find(q=>q.scenario===s)?.[k]);
   const pairs=br.map((v,i)=>typeof v==='number'&&v>0&&typeof cr[i]==='number'?(cr[i]/v-1)*100:null);
   deltas[k].chronological_pair_change_pct=pairs;
   if(ratio>10||pairs.some(v=>v!==null&&v>10))exceeded=true;
   if(pairs.some(v=>v===null))missing=true;
  }
  const verdict=!valid?'unverified':idle?((b.stable&&c.stable&&b.idleZero&&c.idleZero)?'pass idle':'idle not established'):
    missing?'unverified':noisy?'inconclusive noisy':exceeded?'over +10%':'within +10% proxies';
  cmp[label]={verdict,deltas,noise_threshold:'relative min-max spread >15% of median',notes:idle?'Stable zero draws in every sample required.':'CPU proxy median and both adjacent ABBA pairs; high spread is inconclusive, missing is unverified.'};
 }
 summary.scenarios[s]={groups,compare:cmp};
}
for(const r of reports)if(r.errors.length||r.blocked.length||r.mutations.length||!r.auth)summary.issues.push({label:r.label,run:r.runIndex,errors:r.errors,blocked:r.blocked,mutations:r.mutations,auth:r.auth});
const out=process.argv[4]||path.join(path.dirname(process.argv[2]),'compare.json');
fs.writeFileSync(out,JSON.stringify(summary,null,2));
for(const [s,v] of Object.entries(summary.scenarios)){
 for(const [label,c] of Object.entries(v.compare)){
  const delta=c.deltas.combined_cpu_ms_per_draw_frame?.change_pct;
  console.log([s,label,c.verdict,delta==null?'—':delta.toFixed(1)+'%'].join(' | '));
 }
}
console.log('Issues:',JSON.stringify(summary.issues));
