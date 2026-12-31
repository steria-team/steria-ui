// Research-only acceptance runner. Never opens production or uses real auth.
// Usage: node bench_isolated.js output-dir label=artifact-dir [label=artifact-dir ...]
// CHROME_PATH=/usr/bin/google-chrome NODE_PATH=/path/to/node_modules
'use strict';
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { chromium } = require('playwright-core');
const { PNG } = require('pngjs');
const { performance } = require('node:perf_hooks');
const zlib=require('node:zlib');

const out = path.resolve(process.argv[2] || 'perf-results');
const comparisons = process.argv.slice(3).map(arg => {
  const i = arg.indexOf('=');
  if (i < 1) throw Error('Expected label=artifact-directory');
  return { label: arg.slice(0, i), root: path.resolve(arg.slice(i + 1)) };
});
assert(comparisons.length === 1,'One exact diagnostic artifact only');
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
const fixtureFeatureTitle='Тестовый контур';
const fixtureFeatureAddress='Тестовая улица, дом 42';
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
    status:'known',lat:city.lat,lon:city.lon,house:{...building(0),r_name:fixtureFeatureTitle,r_adress:fixtureFeatureAddress},info:{},sources:[],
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
  const ordinary=label==='normal';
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
  const report={label,version,runIndex,phaseOnly,ordinary,chrome:browser.version(),rows:[],requests:{},blocked:[],mutations:[],auth:false,routeProof:[],errors:[],viewportGets:[],detailGets:[],behavior:[],diagLines:[],pointerEvents:[],domProbe:[]};
  const context=await browser.newContext({
    viewport:{width:390,height:844},deviceScaleFactor:3,isMobile:true,hasTouch:true,locale:'ru-RU',
    colorScheme:'light',reducedMotion:'no-preference',serviceWorkers:'block',
  });
  await context.addInitScript(({prefs})=>{
    // The same isolated anonymous synthetic token never leaves this fixture.
    for(const [key,value] of Object.entries(prefs))localStorage.setItem('flutter.'+key,JSON.stringify(value));
    window.__mapDiagPointerEvents=[];
    for(const name of ['pointerdown','pointerup','pointercancel'])addEventListener(name,e=>{
      if(window.__mapDiagPointerEvents.length>=100)return;
      const path=e.composedPath().slice(0,8).filter(x=>x instanceof Element).map(x=>{const r=x.getBoundingClientRect();return {tag:x.tagName,id:x.id,role:x.getAttribute('role'),label:x.getAttribute('aria-label'),labelledby:x.getAttribute('aria-labelledby'),hidden:x.getAttribute('aria-hidden'),tabindex:x.getAttribute('tabindex'),rect:[r.x,r.y,r.width,r.height]};});
      window.__mapDiagPointerEvents.push({name,at:Date.now(),x:e.clientX,y:e.clientY,pointerId:e.pointerId,path});
    },true);
    window.perf={frames:0,draws:0,raf:[],drawTimes:[],touch:[],latencies:[],releaseWallTimes:[]};
    addEventListener('pointerup',()=>window.perf.releaseWallTimes.push(Date.now()),true);
    addEventListener('pointercancel',()=>window.perf.releaseWallTimes.push(Date.now()),true);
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
      if(f!==null){
        if(method==='GET'&&p==='/v1/map/features'){
          report.viewportGets.push({at:Date.now(),query:u.search});
          await sleep(160);
        }
        if(method==='GET'&&p==='/v1/feature/'+featureId){
          report.detailGets.push({at:Date.now(),query:u.search});
          await sleep(160);
        }
        return route.fulfill({status:200,headers:cors,json:f});
      }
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
    if(!ordinary){
      await page.evaluate(()=>document.querySelector('flt-semantics-placeholder')?.click());
      await expectSem('Настройки');await expectSem('Карта');
      await sleep(1500);await tab(1);await sleep(1000);await expectSem('Приблизить карту');
    }else{
      // Never enable Flutter semantics in this isolated ordinary touch context.
      await sleep(1500);await shot('ordinary-home');
      await page.touchscreen.tap(195,798);await sleep(1000);await shot('ordinary-map');
    }
    assert(report.auth,'No mocked verified owner');
    const nonmodal=version.startsWith('7.1.');
    report.nonmodal=nonmodal;
    const getCount=()=>report.viewportGets.length;

    const viewportSettled=async(before,expected)=>{
      // Wait for actual draw-task and request quiescence, not a fixed short
      // sleep. Include the full request history, with a bounded deadline.
      const started=Date.now();let prev=(await state()).frames,last=getCount(),quiet=0;
      while(Date.now()-started<6500){
        await sleep(250);
        const frames=(await state()).frames,gets=getCount();
        quiet=frames===prev&&gets===last?quiet+1:0;prev=frames;last=gets;
        if(Date.now()-started>=1000&&quiet>=4&&gets-before>=expected)return true;
      }
      return false;
    };
    const waitViewport=async(before,n,expected,action)=>{
      const started=Date.now();
      const beforeReleases=(await state()).releaseWallTimes.length;
      await action();
      const released=Date.now();
      const pointerRelease=(await state()).releaseWallTimes.slice(beforeReleases).at(-1)??null;
      const immediate=getCount()-before;
      const settled=await viewportSettled(before,expected);
      if(!ordinary)await expectSem('Объекты в этой области');
      const reads=report.viewportGets.slice(before);
      report.behavior.push({kind:n,started,released,pointerRelease,immediate,settled,reads,
        afterReleaseMs:reads.map(r=>r.at-released),afterPointerReleaseMs:pointerRelease===null?null:reads.map(r=>r.at-pointerRelease)});
      if(!settled||reads.length!==expected)
        report.errors.push(n+': expected '+expected+' settled GETs, observed '+reads.length+' settled='+settled);
      if(expected===1&&nonmodal&&pointerRelease!==null&&reads.some(r=>r.at<pointerRelease))
        report.errors.push(n+': GET observed before browser pointer release');
      return reads;
    };
    // Below contour threshold, then the one first exact viewport request.
    const zoomTap=()=>ordinary?page.touchscreen.tap(356,626):tapSem('Приблизить карту');
    await zoomTap();await sleep(1000);
    if(getCount()!==0)report.errors.push('Unexpected contour GET below zoom15');
    await waitViewport(getCount(),'initial visible zoom',1,zoomTap);
    await shot('map-loaded');
    report.idle_map_stable=await waitQuiet();
    const idleBefore=getCount();
    await measure('idle map',()=>sleep(4000));
    report.behavior.push({kind:'map idle',count:getCount()-idleBefore});
    if(getCount()!==idleBefore)report.errors.push('Idle map made viewport GET');

    const selectedTitle=async()=>{
      await page.waitForFunction(title=>Array.from(document.querySelectorAll('[aria-label],flt-semantics'))
        .some(e=>{
          const label=(e.getAttribute('aria-label')||e.textContent||'');
          const b=e.getBoundingClientRect();
          return label.includes(title)&&b.width>0&&b.height>0&&b.bottom>0&&b.top<innerHeight;
        }),fixtureFeatureTitle,{timeout:8000});
      report.routeProof.push('exact fixture title: '+fixtureFeatureTitle);
    };
    const renderTarget=async()=>{
      // Test fixture has exactly one teal outline. Read rendered pixels to
      // identify its current visible on-screen extent after camera motion;
      // no private data, semantic list fallback, or stale camera estimate.
      // This screenshot is ALWAYS outside the timed interaction window.
      const bytes=await page.screenshot({scale:'css'});
      const {width,height,data}=PNG.sync.read(bytes);
      let minX=width,maxX=-1,minY=height,maxY=-1,count=0;
      for(let y=223;y<height-145;y++){
        for(let x=30;x<width-30;x++){
          const k=(y*width+x)*4;
          if(Math.abs(data[k])+Math.abs(data[k+1]-121)+Math.abs(data[k+2]-107)<24){
            count++;minX=Math.min(minX,x);maxX=Math.max(maxX,x);
            minY=Math.min(minY,y);maxY=Math.max(maxY,y);
          }
        }
      }
      assert(count>=40&&maxX-minX>=35&&maxY-minY>=25,'Exact unique teal fixture contour not visibly tappable');
      const point={x:(minX+maxX)/2,y:(minY+maxY)/2};
      report.behavior.push({kind:'rendered contour physical tap target',point,visibleBounds:[minX,minY,maxX,maxY],matchingPixels:count,
        latestViewport:report.viewportGets.at(-1)?.query??null});
      return point;
    };
    const present=async(point)=>{
      assert(point,'Physical rendered target required');
      await page.touchscreen.tap(point.x,point.y);
      await selectedTitle();await expectSem('Подробнее');
      if(nonmodal)await expectSem('Развернуть шторку');
    };
    const dismiss=async()=>{
      if(nonmodal)await tapSem('Закрыть');
      else await page.touchscreen.tap(195,135);
      await page.getByRole('button',{name:'Подробнее',exact:true}).waitFor({state:'detached',timeout:8000});
      await expectSem('Приблизить карту');
    };
    const settleUI=async()=>{await sleep(700);assert(await waitQuiet(),'Map UI did not settle');};
    const probePoint=async(point,label)=>{
      const probe=await page.evaluate(({x,y,label})=>{
        const describe=e=>{
          const r=e.getBoundingClientRect(),s=getComputedStyle(e);
          const ids=(e.getAttribute('aria-labelledby')||'').split(/\s+/).filter(Boolean);
          return {tag:e.tagName,id:e.id,role:e.getAttribute('role'),label:e.getAttribute('aria-label'),
            labelledby:e.getAttribute('aria-labelledby'),labelledText:ids.map(i=>document.getElementById(i)?.textContent||''),
            hidden:e.getAttribute('aria-hidden'),tabindex:e.getAttribute('tabindex'),title:e.getAttribute('title'),
            text:(e.textContent||'').trim().slice(0,160),rect:[r.x,r.y,r.width,r.height],
            pointerEvents:s.pointerEvents,zIndex:s.zIndex};
        };
        const el=document.elementFromPoint(x,y);let lineage=[],p=el;
        for(let i=0;p&&i<10;i++,p=p.parentElement)lineage.push(describe(p));
        const covering=Array.from(document.querySelectorAll('flt-semantics,[role="button"]')).filter(e=>{
          const r=e.getBoundingClientRect();return r.width>0&&r.height>0&&x>=r.left&&x<=r.right&&y>=r.top&&y<=r.bottom;
        }).slice(0,25).map(describe);
        return {label,point:{x,y},lineage,covering,elements:document.elementsFromPoint(x,y).slice(0,12).map(describe)};
      },{...point,label});
      report.domProbe.push(probe);
    };
    const firstTarget=await renderTarget();
    await probePoint(firstTarget,'visible contour before initial touch or named route');
    if(!ordinary){const p=report.domProbe.at(-1);if(p.covering.some(x=>x.role==='button'&&!x.label&&!x.labelledby&&!x.text&&x.rect[2]>=380&&x.rect[3]>=800))report.errors.push('Anonymous full-map focusable semantic button remains');}
    if(ordinary){
      // The screenshot evidence, not accessibility DOM, proves visible
      // title/close/reselect in this ordinary context. Close coordinates are
      // taken from the previous exact 390x844 viewport diagnostics. No
      // forced semantics activation anywhere in this mode.
      await page.touchscreen.tap(firstTarget.x,firstTarget.y);
      await settleUI();await shot('ordinary-first-open');
      await viewportSettled(getCount(),0);
      await probePoint({x:357,y:408},'ordinary close coordinate');
      await page.touchscreen.tap(357,408);
      await settleUI();await viewportSettled(getCount(),0);
      await shot('ordinary-after-close');
      const target=await renderTarget();
      await probePoint(target,'ordinary visible contour after close / recenter');
      await page.touchscreen.tap(target.x,target.y);
      await settleUI();await shot('ordinary-second-open');
      report.behavior.push({kind:'ordinary physical sequence completed; inspect visible title screenshots'});
    }else{
      // Named accessible list path rather than coordinate-less canvas action.
      // Use explicit actual accessible item; no arbitrary synthetic selection.
      const selectNamed=async()=>{
        await tapSem('Объекты в этой области');
        await sleep(700);
        report.routeProof.push('named list opened; require accessible named row instead of redundant heading role');
        await shot('accessible-list-'+report.routeProof.length);
        const row=page.getByRole('button',{name:/Тестовый контур/}).first();
        await row.waitFor({state:'attached',timeout:8000});
        const box=await row.boundingBox();
        assert(box&&box.width>0&&box.height>0,'No accessible named contour row bounds');
        report.routeProof.push('explicit named object list semantic button: '+fixtureFeatureTitle);
        await probePoint({x:box.x+box.width/2,y:box.y+box.height/2},'named accessible row');
        // Natural Tab traversal is distinct from focusing an arbitrary
        // browser semantic DOM node; Flutter owns its focus system.
        const snapshotFocus=()=>page.evaluate(()=>{
          const chain=[];let el=document.activeElement;
          for(let i=0;el&&i<8;i++){
            const r=el.getBoundingClientRect();chain.push({tag:el.tagName,id:el.id,
              role:el.getAttribute('role'),label:el.getAttribute('aria-label'),
              labelledby:el.getAttribute('aria-labelledby'),activeDescendant:el.getAttribute('aria-activedescendant'),
              tabindex:el.getAttribute('tabindex'),focused:el.matches(':focus'),
              text:(el.textContent||'').trim().slice(0,200),rect:[r.x,r.y,r.width,r.height]});
            el=el.shadowRoot?.activeElement??null;
          }
          return chain;
        });
        const focusRing=async()=>{
          const bytes=await page.screenshot({scale:'css'}),p=PNG.sync.read(bytes),b=await row.boundingBox();
          if(!b)return 0;
          // SteriaPressable draws a 2px theme-primary focus outline. Count
          // saturated blue pixels only along the wide row's top/bottom rim,
          // not text or icon. This confirms the visible engine focus even
          // if browser document.activeElement remains the Flutter host.
          let n=0;
          for(let x=Math.ceil(b.x+20);x<Math.floor(b.x+b.width-20);x++){
            for(const y0 of [b.y,b.y+b.height-1])for(let d=-2;d<=3;d++){
              const y=Math.round(y0+d);
              if(x<0||x>=p.width||y<0||y>=p.height)continue;
              const i=(y*p.width+x)*4,r=p.data[i],g=p.data[i+1],bl=p.data[i+2];
              if(r<90&&bl>140&&bl-r>75&&g-r>25)n++;
            }
          }
          return n;
        };
        let reached=false,baseRing=await focusRing();
        for(let attempt=0;attempt<11;attempt++){
          const focus=await snapshotFocus();
          const rowFocused=await row.evaluate(e=>e.matches(':focus')||document.activeElement===e||
            e.contains(document.activeElement));
          const ring=await focusRing();
          const visibleFocus=ring>Math.max(100,baseRing+75);
          report.behavior.push({kind:'natural Tab focus',attempt,rowFocused,focus,blueRimPixels:ring,initialRimPixels:baseRing,visibleFocus});
          await shot('accessible-tab-'+report.routeProof.length+'-'+attempt);
          if(rowFocused||focus.some(e=>e.role==='button'&&(e.label||e.text).includes(fixtureFeatureTitle))||visibleFocus){
            reached=true;break;
          }
          if(attempt<10){await page.keyboard.press('Tab');await sleep(200);}
        }
        assert(reached,'Natural Tab traversal did not establish focus on exact named row');
        await shot('accessible-keyboard-focused-'+report.routeProof.length);
        // Alternate the two conventional activation keys on separate opens.
        const keyboardOpens=report.behavior.filter(x=>x.kind==='keyboard row activation').length;
        const key=keyboardOpens===0?'Enter':'Space';
        report.behavior.push({kind:'keyboard row activation',key});
        await page.keyboard.press(key);
        await selectedTitle();await expectSem('Подробнее');await expectSem('Развернуть шторку');
      };
      await selectNamed();await settleUI();await shot('accessible-first-open');
      await dismiss();await settleUI();await viewportSettled(getCount(),0);await shot('accessible-after-close');
      const target=await renderTarget();
      await probePoint(target,'visible contour after accessible close / recenter');
      await selectNamed();await settleUI();await shot('accessible-second-open');
      report.behavior.push({kind:'named accessible reselect succeeded',count:1});
    }
    if(report.detailGets.length!==0)report.errors.push('Unexpected feature detail GET on preview');
    assert(report.mutations.length===0,'Unexpected write attempted in map benchmark');
  }catch(e){report.errors.push(e.stack||String(e));await shot('failure').catch(()=>{});}
  finally{
    report.pointerEvents=await page.evaluate(()=>window.__mapDiagPointerEvents??[]).catch(()=>[]);
    fs.writeFileSync(path.join(out,label+'-'+runIndex+'.json'),JSON.stringify(report,null,2));
    console.log(JSON.stringify({label,version,runIndex,rows:report.rows,auth:report.auth,idle_map_stable:report.idle_map_stable,idle_sheet_stable:report.idle_sheet_stable,behavior:report.behavior,ordinary:report.ordinary,nonmodal:report.nonmodal,routeProof:report.routeProof,viewportGets:report.viewportGets,detailGets:report.detailGets,domProbe:report.domProbe,pointerEvents:report.pointerEvents,errors:report.errors,blocked:report.blocked,mutations:report.mutations}));
    await browser.close();await new Promise(r=>server.close(r));
  }
  return report;
}
(async()=>{
 const reports=[await run({...comparisons[0],label:'normal'},0,true),await run({...comparisons[0],label:'accessible'},1,true)];
 fs.writeFileSync(path.join(out,'all.json'),JSON.stringify(reports,null,2));
 if(reports.some(r=>!r.auth||r.mutations.length||r.blocked.length||r.errors.length))process.exitCode=1;
})().catch(e=>{console.error(e);process.exitCode=1});
