// Research-only acceptance runner. Never opens production or uses real auth.
// Usage: node bench_isolated.js output-dir label=artifact-dir [label=artifact-dir ...]
// CHROME_PATH=/usr/bin/google-chrome NODE_PATH=/path/to/node_modules
'use strict';
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { chromium } = require('playwright-core');
const { performance } = require('node:perf_hooks');
const zlib=require('node:zlib');

const out = path.resolve(process.argv[2] || 'perf-results');
const comparisons = process.argv.slice(3).map(arg => {
  const i = arg.indexOf('=');
  if (i < 1) throw Error('Expected label=artifact-directory');
  return { label: arg.slice(0, i), root: path.resolve(arg.slice(i + 1)) };
});
assert(comparisons.length >= 2);
fs.mkdirSync(out, { recursive: true });
const chrome = process.env.CHROME_PATH;
assert(chrome, 'Use preinstalled runner Chrome via CHROME_PATH');
const fixtureToken = 'steria-offline-benchmark-fixture-not-a-real-session';
const types = {
  '.html':'text/html', '.js':'application/javascript', '.json':'application/json',
  '.wasm':'application/wasm', '.png':'image/png', '.jpg':'image/jpeg',
  '.webp':'image/webp', '.ttf':'font/ttf', '.otf':'font/otf',
};
const sleep = ms => new Promise(r => setTimeout(r, ms));
const city = {
  id:'spb', name:'Санкт-Петербург', lat:59.934087, lon:30.306124,
  zoom:13, bounds:[29.4,59.55,31,60.25], footprints:true,
  building_research_enabled:true, research_enabled:false, illustration_enabled:true,
};
const catalog = { cities: [city, {
  id:'samui', name:'Самуи', lat:9.512, lon:100.005, zoom:12,
  bounds:[99.89,9.4,100.13,9.62], footprints:true, building_research_enabled:false,
}] };
const building = i => ({
  r_name: i === 0 ? 'Исаакиевский собор' : 'Тестовый дом '+i,
  r_adress: i === 0 ? 'Исаакиевская площадь, 4' : 'Тестовая улица, дом '+i,
  r_years_string:i===0?'1818–1858':'1900', r_architect:'Монферран О.',
  r_style:'Классицизм', lat:city.lat+i*0.0003, lon:city.lon+i*0.0003,
  distance_m:i*40, purpose:{now:'Музей и действующий храм',was:'Собор',ai:false},
});
const featureId='spb-osm-way-42';
const polygon = {
  type:'FeatureCollection',truncated:false,features:[{
    type:'Feature',id:featureId,
    properties:{name:'Тестовый контур',address:'Тестовая улица, дом 42',source:'osm',has_info:true,has_meaningful_info:true},
    geometry:{type:'Polygon',coordinates:[[
      [city.lon-.004,city.lat-.002],[city.lon+.004,city.lat-.002],
      [city.lon+.004,city.lat+.002],[city.lon-.004,city.lat+.002],
      [city.lon-.004,city.lat-.002]
    ]]},
  }],
};
function jsonFixture(u) {
  const p=u.pathname;
  if(p==='/v1/auth')return {providers:['yandex'],owner_only:true};
  if(p==='/v1/auth/owner')return {owner:true};
  if(p==='/v1/cities')return catalog;
  if(p==='/v1/city/houses')return {houses:[],featured:[],total:0,next_offset:null};
  if(p==='/v1/house/nearby')return {house:building(0),nearby:[1,2,3,4,5].map(building)};
  if(p==='/v1/map/features')return polygon;
  if(p==='/v1/feature/'+featureId)return {
    city:'spb',id:featureId,name:'Тестовый контур',address:'Тестовая улица, дом 42',
    status:'known',lat:city.lat,lon:city.lon,house:building(0),info:{},sources:[],
  };
  if(p==='/v1/house') return building(0);
  if(p==='/v1/suggest')return {suggestions:[]};
  if(p==='/v1/illustrations/stats')return {drawn:41,failed:3,drawn_today:7,left_today:13,per_day:20,owner:{spent_usd:1.234,since:'2026-12-30',notes:[]}};
  if(p==='/v1/illustrations/mine')return {drawings:[]};
  if(p==='/v1/admin/ai-expenses')return {
    day:u.searchParams.get('day')||'2026-12-31',currency:'RUB',
    coverage_started_at:'2026-12-31T00:00:00Z',historical_complete:false,call_count:0,
    reserved_milli_rub:0,estimated_milli_rub:0,actual_milli_rub:null,unknown_exposure_milli_rub:0,
    unpriced_call_count:0,by_operation:[],calls:[],next_offset:null,
  };
  if(p==='/v1/admin/card-auto-budget')return {
    enabled:false,configured:false,owner_enabled:false,halted:false,day:'2026-12-31',
    limit_milli_rub:200000,reserved_milli_rub:0,remaining_milli_rub:200000,unknown_exposure_milli_rub:0,
  };
  if(p==='/v1/version')return {version:'0.25.14',updated_at:'2026-12-31T00:00:00Z'};
  if(p.startsWith('/v1/building-research/'))return {
    city:u.searchParams.get('city')||'spb',id:p.split('/').at(-1),status:'known',
    search_available:false,entry_available:false,free_status:'known',auto_status:'disabled',
    auto_image_status:'disabled',building_facts:{},found_fields:[],missing_fields:[],quota:{owner:true},
    accuracy:u.searchParams.get('accuracy')||'balanced',facts_revision:'fixture-stable',
  };
  return null;
}
function localServer(root) {
  const server=http.createServer((req,res)=>{
    const pathname=decodeURIComponent(new URL(req.url,'http://fixture').pathname);
    const prefix='/steria-ui/';
    if(!pathname.startsWith(prefix)){res.writeHead(404).end();return;}
    const relative=pathname.slice(prefix.length)||'index.html';
    const file=path.resolve(root,relative);
    if(!file.startsWith(root+path.sep)||!fs.existsSync(file)||!fs.statSync(file).isFile()){
      res.writeHead(404).end();return;
    }
    res.writeHead(200,{'content-type':types[path.extname(file)]||'application/octet-stream',
      'Cache-Control':'no-store'});
    fs.createReadStream(file).pipe(res);
  });
  return new Promise(resolve=>server.listen(0,'127.0.0.1',()=>resolve(server)));
}
const percentile=(list,p)=>{const a=[...list].sort((x,y)=>x-y);return a.length?a[Math.ceil((a.length-1)*p)]:null;};
const rounded=x=>x==null?null:+x.toFixed(2);

async function run({label,root},runIndex,short){
  const version=JSON.parse(fs.readFileSync(path.join(root,'version.json'),'utf8')).version;
  const server=await localServer(root);
  const origin='http://127.0.0.1:'+server.address().port;
  const url=origin+'/steria-ui/?offline-perf=1';
  const browser=await chromium.launch({
    executablePath:chrome,headless:true,
    args:['--use-angle=swiftshader','--enable-unsafe-swiftshader',
      '--disable-background-networking','--disable-component-update',
      '--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1'],
  });
  const phaseOnly=process.env.PERF_PHASE1_ONLY==='1';
  const report={label,version,runIndex,phaseOnly,chrome:browser.version(),rows:[],requests:{},blocked:[],mutations:[],auth:false,routeProof:[],errors:[]};
  const context=await browser.newContext({
    viewport:{width:390,height:844},deviceScaleFactor:3,isMobile:true,hasTouch:true,locale:'ru-RU',
    colorScheme:'light',reducedMotion:'no-preference',serviceWorkers:'block',
  });
  await context.addInitScript(({prefs})=>{
    // The same isolated anonymous synthetic token never leaves this fixture.
    for(const [key,value] of Object.entries(prefs))localStorage.setItem('flutter.'+key,JSON.stringify(value));
    window.perf={frames:0,draws:0,raf:[],drawTimes:[],touch:[],latencies:[]};
    let dirty=false,lastRaf=-1,pendingPointer=null;
    window.__perfResetPointer=()=>{pendingPointer=null};
    const oldRAF=window.requestAnimationFrame;
    window.requestAnimationFrame=function(cb){
      return oldRAF.call(this,t=>{
        if(t!==lastRaf){lastRaf=t;window.perf.raf.push(t)}
        return cb(t);
      });
    };
    // Do not create our own RAF callback: idle must remain idle.
    addEventListener('pointerdown',()=>{pendingPointer=performance.now();window.perf.touch.push(pendingPointer)},true);
    for(const type of [window.WebGLRenderingContext,window.WebGL2RenderingContext]){
      if(!type)continue;
      for(const name of ['drawArrays','drawElements','drawArraysInstanced','drawElementsInstanced','drawRangeElements']){
        const original=type.prototype[name];if(!original)continue;
        type.prototype[name]=function(...args){
          window.perf.draws++;
          if(!dirty){
            dirty=true;window.perf.frames++;
            const t=performance.now();window.perf.drawTimes.push(t);
            if(pendingPointer!==null){window.perf.latencies.push(t-pendingPointer);pendingPointer=null}
            setTimeout(()=>{dirty=false},0);
          }
          return original.apply(this,args);
        }
      }
    }
  },{prefs:{
    'account.session':fixtureToken,'account.provider':'yandex',
    'appearance.design':'glass','appearance.themeMode':'light','appearance.animations':true,
    'location.city':'spb','location.cities':JSON.stringify(catalog),
    'location.enabled':true,'location.research_accuracy':'balanced',
    'onboarding.seen':true,'release.seenVersion':version,
  }});
  const cors={'access-control-allow-origin':origin,
    'access-control-allow-headers':'authorization,content-type,x-steria-intent,*',
    'access-control-allow-methods':'GET,HEAD,OPTIONS'};
  const font='/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf';
  // The only continued requests are the exact loopback artifact origin.
  // API, tiles, fonts, CanvasKit CDN are returned from local bytes or blocked.
  await context.route('**/*',async route=>{
    const req=route.request(),u=new URL(req.url()),method=req.method();
    if(u.origin===origin&&['GET','HEAD'].includes(method))return route.continue();
    const key=u.hostname+u.pathname;report.requests[key]=(report.requests[key]||0)+1;
    if(method==='OPTIONS')return route.fulfill({status:204,headers:cors});
    if(!['GET','HEAD'].includes(method)){
      report.mutations.push({method,path:u.pathname});
      return route.fulfill({status:403,headers:cors,body:'offline benchmark rejects writes'});
    }
    if(u.hostname==='steria-production.up.railway.app'){
      const p=u.pathname;
      if(p==='/v1/auth/owner'){
        if(req.headers()['authorization']!=='Bearer '+fixtureToken)return route.fulfill({status:401,headers:cors});
        report.auth=true;
      }
      if(!['/v1/auth','/v1/auth/owner','/v1/version','/test'].includes(p)&&
        req.headers()['authorization']!=='Bearer '+fixtureToken){
        report.blocked.push({reason:'private read without fixture bearer',path:p});
        return route.fulfill({status:401,headers:cors});
      }
      if(p==='/test')return route.fulfill({status:200,headers:cors,body:'OK'});
      const f=jsonFixture(u);
      if(f!==null)return route.fulfill({status:200,headers:cors,json:f});
      // Absent drawings are normal and no button is ever tapped to start.
      if(p.startsWith('/v1/illustration/')||p.startsWith('/v1/purpose/'))
        return route.fulfill({status:204,headers:cors});
      return route.fulfill({status:404,headers:cors,json:{}});
    }
    if(u.hostname==='tile.openstreetmap.org')return route.fulfill({path:path.join(root,'icons/Icon-192.png'),headers:cors});
    if(u.hostname==='www.gstatic.com'&&u.pathname.includes('flutter-canvaskit')){
      const parts=u.pathname.split('/');const basename=parts.at(-1);
      const sub=['chromium','webparagraph'].includes(parts.at(-2))?parts.at(-2)+'/'+basename:basename;
      const file=path.join(root,'canvaskit',sub);
      if(fs.existsSync(file))return route.fulfill({path:file,headers:cors,contentType:types[path.extname(file)]||'application/octet-stream'});
    }
    if(u.hostname==='fonts.gstatic.com'&&fs.existsSync(font))return route.fulfill({path:font,headers:cors,contentType:'font/ttf'});
    report.blocked.push({reason:'unlisted external read',host:u.hostname,path:u.pathname});
    return route.abort('blockedbyclient');
  });
  const page=await context.newPage();
  page.on('pageerror',e=>report.errors.push(e.message.slice(0,300)));
  const cdp=await context.newCDPSession(page),system=await browser.newBrowserCDPSession();
  await cdp.send('Performance.enable');
  const state=()=>page.evaluate(()=>window.perf);
  const cpu=async()=>{
    const {processInfo}=await system.send('SystemInfo.getProcessInfo');
    const sum=type=>processInfo.filter(p=>p.type.toLowerCase()===type).reduce((a,p)=>a+p.cpuTime*1000,0);
    return {gpu:sum('gpu'),page:sum('renderer')};
  };
  const get=async()=>({...await state(),...await cpu()});
  const sw=dy=>cdp.send('Input.synthesizeScrollGesture',{x:195,y:420,yDistance:dy,speed:900,gestureSourceType:'touch'});
  const sem=async(name,role='button',last=false)=>{
    const loc=page.getByRole(role,{name,exact:typeof name==='string'});
    const it=last?loc.last():loc.first();
    await it.waitFor({state:'attached',timeout:8000});
    return it;
  };
  const expectSem=async(name,role='button')=>{await sem(name,role);report.routeProof.push(String(name));};
  const tapSem=async(name,role='button',last=false)=>{
    const it=await sem(name,role,last);const b=await it.boundingBox();
    assert(b&&b.width>0&&b.height>0,'No visible bounds '+name);
    const x=b.x+b.width/2,y=b.y+b.height/2;
    assert(x>=0&&x<=390&&y>=0&&y<=844,'Offscreen target '+name);
    await page.touchscreen.tap(x,y);
  };
  const tab=async n=>tapSem(['Поиск','Карта','Настройки'][n]);
  const shot=async name=>page.screenshot({path:path.join(out,label+'-'+runIndex+'-'+name+'.png')});
  const measure=async(name,action)=>{
    await page.evaluate(()=>window.__perfResetPointer());
    const before=await get(),start=performance.now();
    await action();const after=await get(),seconds=(performance.now()-start)/1000;
    const frames=after.frames-before.frames,draws=after.draws-before.draws;
    const dGpu=after.gpu-before.gpu,dPage=after.page-before.page;
    if(dGpu<0||dPage<0)throw Error('CPU process counter reset during '+name);
    const raf=after.raf.slice(Math.max(0,before.raf.length-1));
    const intervals=raf.slice(1).map((x,i)=>x-raf[i]),active=intervals.filter(x=>x<=250);
    const latency=after.latencies.slice(before.latencies.length);
    report.rows.push({scenario:name,seconds:rounded(seconds),frames,draws,
      draw_fps:rounded(frames/seconds),draws_per_frame:frames?rounded(draws/frames):null,
      gpu_cpu_ms_per_draw_frame:frames?rounded(dGpu/frames):null,
      renderer_cpu_ms_per_draw_frame:frames?rounded(dPage/frames):null,
      combined_cpu_ms_per_draw_frame:frames?rounded((dGpu+dPage)/frames):null,
      combined_cpu_ms_per_second:rounded((dGpu+dPage)/seconds),
      raf_interval_p95_ms:rounded(percentile(active,.95)),raf_active_intervals:active.length,
      raf_gaps_over_250ms:intervals.length-active.length,
      active_intervals_over_16_7ms:active.filter(x=>x>16.7).length,
      first_draw_after_pointer_p95_ms:rounded(percentile(latency,.95)),pointer_samples:latency.length,
      pointerdowns:after.touch.length-before.touch.length,
    });
  };
  const scrolls=async()=>{for(let i=0;i<(short?1:4);i++){await sw(-300);await sw(300)}};
  const waitQuiet=async()=>{
    // Bounded stabilization before idle only; report if the app never settles.
    let previous=(await state()).frames,streak=0;
    for(let i=0;i<10;i++){
      await sleep(500);const next=(await state()).frames;
      streak=next===previous?streak+1:0;previous=next;
      if(streak===2)return true;
    }
    return false;
  };
  try{
    await page.goto(url,{waitUntil:'domcontentloaded',timeout:60000});
    await page.waitForFunction(()=>window.perf&&window.perf.frames>0,null,{timeout:60000});
    // Enable actual Flutter accessibility semantics in both builds. This is
    // an explicit measured configuration, not ordinary-phone CPU.
    // Flutter's screen-reader activation placeholder is intentionally outside
    // the viewport; dispatch its semantic activation in this local fixture.
    await page.evaluate(()=>document.querySelector('flt-semantics-placeholder')?.click());
    await expectSem('Настройки');await expectSem('Карта');assert(report.auth,'No mocked verified owner');
    await sleep(1500);await shot('home');
    report.idle_home_stable=await waitQuiet();
    await measure('idle home',()=>sleep(short?1000:4000));
    await measure('scroll home',scrolls);await sleep(800);
    await measure('switch tabs',async()=>{
      for(const i of (short?[1,2,0]:[1,2,0,1,2,0])){
        await tab(i);await sleep(900);
        if(i===1)await expectSem('Приблизить карту');
        if(i===2)await expectSem('Настройки','heading');
        if(i===0)await expectSem(/Исаакиевский собор/);
      }
    });
    await tab(2);await sleep(1000);await shot('settings');await measure('scroll settings',scrolls);
    await tab(0);await sleep(1000);
    if(phaseOnly){
      // A press is deliberately cancelled before a card can open. This
      // exercise isolates feedback and cancelled gesture safety.
      await sw(900);await sleep(400);report.press_start_stable=await waitQuiet();
      const card=await sem(/Исаакиевский собор/);
      const bounds=await card.boundingBox();
      assert(bounds,'No fixture card bounds');
      const cx=bounds.x+bounds.width/2;
      const cy=(Math.max(bounds.y,150)+Math.min(bounds.y+bounds.height,650))/2;
      assert(cx>0&&cx<390&&cy>150&&cy<650,'No visible fixture card for press test');
      await measure('press cancel cards',async()=>{
        for(let i=0;i<10;i++){
          await cdp.send('Input.dispatchTouchEvent',{type:'touchStart',touchPoints:[{x:cx,y:cy,id:0,radiusX:2,radiusY:2}]});
          await sleep(60);
          await cdp.send('Input.dispatchTouchEvent',{type:'touchCancel',touchPoints:[]});
          await sleep(60);
        }
        await sleep(350);await expectSem('Поиск','heading');
        assert(await page.getByRole('button',{name:'Открыть целиком',exact:true}).count()===0,'Cancelled fixture press opened card');
      });
      report.rapid_tabs_start_stable=await waitQuiet();
      const targets=await Promise.all(['Настройки','Поиск'].map(async n=>{
        const b=await (await sem(n)).boundingBox();
        assert(b&&b.width>0&&b.height>0,'Missing tab '+n);
        return {x:b.x+b.width/2,y:b.y+b.height/2};
      }));
      await measure('rapid alternating tabs',async()=>{
        for(let i=0;i<20;i++){
          const point=targets[i%2];
          await page.touchscreen.tap(point.x,point.y);await sleep(25);
        }
        await sleep(900);await expectSem('Поиск','heading');
      });
      if(runIndex<comparisons.length&&process.env.PERF_DIAGNOSTIC_TRACE==='1'){
        // Separate untimed diagnostics. Never enable tracing in the primary
        // measured windows; Chrome event durations are software trace data,
        // not physical GPU time. No network or account events are collected.
        const events=[];let truncated=false,started=false;
        const data=e=>{const room=100000-events.length;if(room>0)events.push(...e.value.slice(0,room));if(e.value.length>room)truncated=true;};
        cdp.on('Tracing.dataCollected',data);
        const complete=new Promise(resolve=>cdp.once('Tracing.tracingComplete',resolve));
        try{
          await sleep(500);
          await cdp.send('Tracing.start',{
            categories:'cc,viz,gpu,devtools.timeline,disabled-by-default-devtools.timeline.frame',
            options:'record-until-full',transferMode:'ReportEvents',
          });
          started=true;
          const start=performance.now();
          let taps=0;
          for(const i of [1,2,0,1,2,0]){
            if(performance.now()-start>25000)break;
            await tab(i);taps++;await sleep(900);
          }
          await cdp.send('Tracing.end');started=false;
          await Promise.race([complete,sleep(10000).then(()=>{throw Error('trace completion timed out')})]);
          const summary={taps,events:events.length,truncated,counts:{},duration_us:{}};
          for(const e of events){
            if(!/BeginFrame|DrawFrame|RasterTask|Paint|UpdateLayer|Commit|Composite|Animation|SubmitCompositorFrame|SwapBuffers|PipelineReporter|Layout/i.test(e.name||''))continue;
            summary.counts[e.name]=(summary.counts[e.name]||0)+1;
            if(Number.isFinite(e.dur))summary.duration_us[e.name]=(summary.duration_us[e.name]||0)+e.dur;
          }
          report.traceDiagnostic=summary;
          fs.writeFileSync(path.join(out,label+'-'+runIndex+'-tabs-trace.json.gz'),zlib.gzipSync(JSON.stringify({traceEvents:events})));
        }catch(e){report.errors.push('untimed trace unavailable: '+String(e.message).slice(0,200));}
        finally{
          if(started)await cdp.send('Tracing.end').catch(()=>{});
          cdp.off('Tracing.dataCollected',data);
        }
      }
      return report;
    }
    const house=/Исаакиевский собор/;
    const open=async()=>{await tapSem(house);await expectSem('Открыть целиком')};
    const close=async()=>{await page.touchscreen.tap(39,37);await expectSem('Поиск','heading')};
    await measure('open and close house',async()=>{
      for(let i=0;i<(short?1:3);i++){await open();await sleep(1100);await close();await sleep(1100)}
    });
    await open();await sleep(900);await shot('house');
    await measure('scroll house',scrolls);
    await sw(-300);await sleep(500);report.idle_house_stable=await waitQuiet();
    await measure('idle house',()=>sleep(short?1000:3000));
    // Optional photo and map-sheet scenes must be visibly validated, not
    // silently counted as navigation when semantics are missing.
    try{
      await sw(300);await sleep(300);
      await measure('photo viewer',async()=>{
        await tapSem('Открыть целиком');await sleep(500);await expectSem('Закрыть');
        await tapSem('Закрыть','button',true);await sleep(500);
        await expectSem('Открыть целиком');
      });
      // Capture outside measurement; screenshot encoding is not frame cost.
      await tapSem('Открыть целиком');await sleep(300);await shot('photo');
      await tapSem('Закрыть','button',true);await sleep(300);
    }catch(e){report.errors.push('photo scene not verified: '+e.message.slice(0,200))}
    await close();await sleep(700);
    try{
      await tab(1);await sleep(900);
      // Original SPB overview zoom is 13; contours render from zoom 15.
      for(let i=0;i<2;i++){await tapSem('Приблизить карту');await sleep(1200)}
      // Polygon features have no separate semantics marker; the viewport
      // list proves loaded contours, then the exact center tap opens its sheet.
      await expectSem('Объекты в этой области');
      assert(Object.keys(report.requests).some(k=>k.endsWith('/v1/map/features')),'No contour fixture request');
      await shot('map');
      const openSheet=async()=>{await page.touchscreen.tap(195,420);await expectSem('Подробнее');await sleep(500)};
      const closeSheet=async()=>{await page.touchscreen.tap(195,135);await sleep(500);await expectSem('Приблизить карту')};
      await measure('map sheet',async()=>{await openSheet();await closeSheet()});
      await openSheet();await shot('map-sheet');await closeSheet();
    }catch(e){report.errors.push('map sheet not verified: '+e.message.slice(0,200))}
    await tab(0);await sleep(700);
    await page.touchscreen.tap(195,730);await sleep(900);await expectSem('Отмена');await shot('search');
    await measure('search field focused',()=>sleep(short?1000:4000));
    assert(report.mutations.length===0,'Unexpected write attempted in benchmark');
  }catch(e){report.errors.push(e.stack||String(e));await shot('failure').catch(()=>{});}
  finally{
    fs.writeFileSync(path.join(out,label+'-'+runIndex+'.json'),JSON.stringify(report,null,2));
    console.log(JSON.stringify({label,version,runIndex,rows:report.rows,traceDiagnostic:report.traceDiagnostic,errors:report.errors,blocked:report.blocked,mutations:report.mutations}));
    await browser.close();await new Promise(r=>server.close(r));
  }
  return report;
}
(async()=>{
 const short=process.env.PERF_SHORT==='1';
 const order=short?comparisons:[...comparisons,...comparisons.slice().reverse()];
 const reports=[];
 for(let i=0;i<order.length;i++)reports.push(await run(order[i],i,short));
 fs.writeFileSync(path.join(out,'all.json'),JSON.stringify(reports,null,2));
 const required=process.env.PERF_PHASE1_ONLY==='1'?['idle home','scroll home','switch tabs','scroll settings','press cancel cards','rapid alternating tabs']:['idle home','scroll home','switch tabs','scroll settings','open and close house'];
 if(reports.some(r=>!r.auth||r.mutations.length||required.some(name=>!r.rows.some(x=>x.scenario===name))))process.exitCode=1;
})().catch(e=>{console.error(e);process.exitCode=1});
