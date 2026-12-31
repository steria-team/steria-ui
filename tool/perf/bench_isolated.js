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
const { createHash } = require('node:crypto');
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
const lateAddress='Тестовая улица, дом 42';
const lateBuilding={r_name:'Тестовый дом',r_adress:lateAddress,r_years_string:'1900',r_architect:'Тестовый архитектор',r_style:'Классицизм',lat:59.9345,lon:30.3075};
const lateId=createHash('sha256').update(lateAddress+'|'+lateBuilding.lat.toFixed(6)+'|'+lateBuilding.lon.toFixed(6)).digest('hex').slice(0,16);
const classicPath='/v1/illustration/46c21a0ced64be76';
const betaPath=classicPath+'/beta';
const syntheticDrawing=(beta)=>{
  // Synthetic, clearly distinct flat geometric color bands; no real AI work.
  const p=new PNG({width:960,height:640});
  for(let y=0;y<p.height;y++)for(let x=0;x<p.width;x++){
    const k=(y*p.width+x)*4,band=(Math.floor(x/160)+Math.floor(y/160))%2;
    const rgb=beta?(band?[135,28,170]:[245,153,40]):(band?[10,150,130]:[225,236,150]);
    p.data[k]=rgb[0];p.data[k+1]=rgb[1];p.data[k+2]=rgb[2];p.data[k+3]=255;
  }
  return PNG.sync.write(p);
};
const classicBytes=syntheticDrawing(false),betaBytes=syntheticDrawing(true);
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
  if(p==='/v1/house') return u.searchParams.get('address')===lateAddress?lateBuilding:building(0);
  if(p==='/v1/suggest')return {suggestions:u.searchParams.get('q')==='Тестовый дом'?[{type:'house',title:lateAddress,subtitle:'Тестовый дом',query:lateAddress}]:['Исаакиевская','Исаакиевский'].includes(u.searchParams.get('q'))?[{
    type:'house',title:'Исаакиевская площадь, 4',subtitle:'Исаакиевский собор',query:'Исаакиевская площадь, 4'
  }]:[]};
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
  const report={label,version,runIndex,phaseOnly,chrome:browser.version(),rows:[],requests:{},blocked:[],mutations:[],auth:false,routeProof:[],errors:[],viewportGets:[],detailGets:[],behavior:[],suggestGets:[],houseGets:[],researchGets:[],drawingGets:[]};
  let readyFixture=false,lateEnabled=false,latePending=false,lateRelease=null,lateGate=null;
  const context=await browser.newContext({
    viewport:{width:390,height:844},deviceScaleFactor:3,isMobile:true,hasTouch:true,locale:'ru-RU',
    colorScheme:'light',reducedMotion:'no-preference',serviceWorkers:'block',
  });
  await context.addInitScript(({prefs})=>{
    // The same isolated anonymous synthetic token never leaves this fixture.
    for(const [key,value] of Object.entries(prefs))localStorage.setItem('flutter.'+key,JSON.stringify(value));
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
      let f=jsonFixture(u);
      if(method==='GET'&&readyFixture&&[classicPath,betaPath].includes(p)){
        report.drawingGets.push({at:Date.now(),path:p});
        await sleep(160);
        return route.fulfill({status:200,headers:cors,contentType:'image/png',body:p===classicPath?classicBytes:betaBytes});
      }
      if(p==='/v1/house'&&readyFixture&&u.searchParams.get('address')!==lateAddress)
        f={...f,illustration:classicPath+'?v=2',illustration_beta:betaPath+'?v=2'};
      if(method==='GET'&&lateEnabled&&p==='/v1/building-research/'+lateId){
        latePending=true;report.behavior.push({kind:'late fact mock GET pending',path:p,at:Date.now()});
        await Promise.race([lateGate,sleep(10000)]);
        f={city:'spb',requested_id:lateId,id:lateId,status:'partial',stage:'done',
          search_available:false,entry_available:false,free_status:'known',auto_status:'disabled',auto_image_status:'disabled',
          accuracy:'balanced',facts_revision:'synthetic-late-purpose',
          building_facts:{purpose:{value:'Тестовое назначение',confidence:'source_reported',
            sources:[{value:'Тестовое назначение',confidence:'source_reported',source:{url:'https://example.org/mock/archive',title:'Synthetic fixture'}}]}},
          found_fields:['purpose'],missing_fields:[],filtered_fields:[],quota:{owner:true}};
        report.behavior.push({kind:'late mock fact response sent',at:Date.now(),field:'purpose'});
      }
      if(f!==null){
        if(method==='GET'&&p==='/v1/suggest'){
          report.suggestGets.push({at:Date.now(),query:u.searchParams.get('q')});
          await sleep(160);
        }
        if(method==='GET'&&p==='/v1/house'){
          report.houseGets.push({at:Date.now(),query:u.search});
          await sleep(160);
        }
        if(method==='GET'&&p.startsWith('/v1/building-research/'))report.researchGets.push({at:Date.now(),path:p,entry:false});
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
    // Ordinary physical route, never activate Flutter accessibility DOM.
    await sleep(1500);assert(report.auth,'No mocked verified owner');
    await shot('home');
    report.idle_home_stable=await waitQuiet();
    await measure('idle home',()=>sleep(4000));
    const settleUI=async()=>{await sleep(700);assert(await waitQuiet(),'UI did not settle');};
    const photoTarget=async(kind)=>{
      // Both exact artifacts contain the same curated known Isaak photo.
      // Find its blue-sky photo region on the current actual screenshot,
      // not a stale offscreen semantics box. Never scan during timing.
      const bytes=await page.screenshot({scale:'css'}),p=PNG.sync.read(bytes);
      const ys=[];const min=kind==='home'?195:65,max=kind==='home'?325:245;
      for(let y=min;y<=max;y++){
        let n=0;
        for(const [l,r] of [[22,95],[295,368]])for(let x=l;x<r;x++){
          const k=(y*p.width+x)*4,a=p.data[k],g=p.data[k+1],b=p.data[k+2];
          if(a<110&&b>110&&b-a>45&&g>60)n++;
        }
        if(n>35)ys.push(y);
      }
      assert(ys.length>20,'Known fixture photo region not visible: '+kind);
      const target={x:195,y:ys[Math.floor(ys.length/2)]};
      report.behavior.push({kind:'visible known photo target',surface:kind,target,blueRows:ys.length,range:[ys[0],ys.at(-1)]});
      return target;
    };
    const tap=({x,y})=>page.touchscreen.tap(x,y);
    const homeTarget=await photoTarget('home');
    await measure('open known card',async()=>{await tap(homeTarget);await settleUI();});
    await shot('card-open');
    report.idle_house_stable=await waitQuiet();
    await measure('idle card',()=>sleep(4000));
    const cardScroll=dy=>cdp.send('Input.synthesizeScrollGesture',{
      x:195,y:600,yDistance:dy,speed:900,gestureSourceType:'touch',preventFling:true,
    });
    await measure('scroll known card',async()=>{for(let i=0;i<4;i++){await cardScroll(-300);await cardScroll(300);}await settleUI();});
    await cardScroll(1000);await settleUI();await shot('card-top-after-scroll');
    const target=await photoTarget('card');
    await measure('open photo viewer',async()=>{await tap(target);await settleUI();});
    await shot('photo-fit');
    report.idle_photo_stable=await waitQuiet();
    await measure('idle photo viewer',()=>sleep(4000));
    const doubleTap=async()=>{await page.touchscreen.tap(195,420);await sleep(55);await page.touchscreen.tap(195,420);await settleUI();};
    await measure('photo double zoom in',doubleTap);await shot('photo-zoomed');
    await measure('photo double zoom out',doubleTap);await shot('photo-fit-restored');
    await measure('close photo viewer',async()=>{await page.touchscreen.tap(351,35);await settleUI();});
    await shot('card-after-viewer-close');
    await measure('close known card',async()=>{await page.touchscreen.tap(39,37);await settleUI();});
    await shot('home-after-card-close');

    const typeSearch=async(query)=>{
      const count=report.suggestGets.length;
      await page.touchscreen.tap(195,730);await sleep(350);
      await page.keyboard.insertText(query);
      const typedAt=Date.now();
      // One deterministic response after the normal application's debounce.
      const start=Date.now();
      while(report.suggestGets.length===count&&Date.now()-start<3000)await sleep(100);
      // The focused caret is intentionally animated. Do not mistake it for
      // decorative idle redraw: wait for deterministic160ms response +
      // ample panel transition instead of requiring zero draw quiescence.
      await sleep(800);
      const reads=report.suggestGets.slice(count);
      report.behavior.push({kind:'suggestion request',query,typedAt,reads,afterTypingMs:reads.map(r=>r.at-typedAt)});
      if(reads.length!==1||reads[0].query!==query)report.errors.push('Expected one exact suggestion GET for '+query);
    };
    await measure('search focus and suggestion',()=>typeSearch('Исаакиевская'));
    await shot('search-suggestion-first');
    await measure('search cancel',async()=>{await page.touchscreen.tap(325,610);await settleUI();});
    await shot('search-cancelled');
    report.idle_search_closed_stable=await waitQuiet();
    await measure('idle search unfocused',()=>sleep(4000));
    await typeSearch('Исаакиевский');await shot('search-suggestion-second');
    const beforeHouse=report.houseGets.length;
    // One-row suggestions panel sits immediately above the search input
    // (y704..756); row y~650..686, away from header and close control.
    await measure('search named suggestion select',async()=>{
      await page.touchscreen.tap(195,660);
      const start=Date.now();while(report.houseGets.length===beforeHouse&&Date.now()-start<3000)await sleep(100);
      await settleUI();
    });
    const picked=report.houseGets.slice(beforeHouse);
    report.behavior.push({kind:'named suggestion selection GET',reads:picked});
    if(picked.length!==1)report.errors.push('Expected one selected house GET');
    await shot('search-selected-card');
    if(version.startsWith('7.2.')){
      await page.touchscreen.tap(39,37);await settleUI();await shot('new-home-before-candidate-only');
      readyFixture=true;
      await tap(await photoTarget('home'));await settleUI();await shot('new-ready-card-top');
      const beginDrag=async(x,y)=>cdp.send('Input.dispatchTouchEvent',{type:'touchStart',touchPoints:[{x,y,id:0,radiusX:2,radiusY:2}]});
      const moveDrag=async(x,y)=>cdp.send('Input.dispatchTouchEvent',{type:'touchMove',touchPoints:[{x,y,id:0,radiusX:2,radiusY:2}]});
      const endDrag=async(cancel=false)=>cdp.send('Input.dispatchTouchEvent',{type:cancel?'touchCancel':'touchEnd',touchPoints:[]});
      const drag=async(x,y,dx,dy,cancel=false,heldShot=null,onMove=null)=>{
        await beginDrag(x,y);
        for(let j=1;j<=7;j++){
          await moveDrag(x+dx*j/7,y+dy*j/7);
          if(onMove)onMove(j);
          await sleep(40);
        }
        if(heldShot)await shot(heldShot); // visual proof, NOT timed.
        await sleep(120);await endDrag(cancel);
      };
      // New-only card stretch, sticky title and return-to-top. Screenshot
      // held gesture outside timed windows; no old comparative ratio.
      await drag(195,150,0,100,false,'new-card-stretch-held');await settleUI();await shot('new-card-stretch-returned');
      await cardScroll(-420);await settleUI();await shot('new-card-sticky-title');
      await cardScroll(1000);await settleUI();await shot('new-card-top-restored');
      await tap(await photoTarget('card'));await settleUI();await shot('new-photo-fit');
      await drag(195,420,0,70,true,'new-photo-drag-cancel-held');await settleUI();await shot('new-photo-cancel-restored');
      await drag(195,420,0,50,false,'new-photo-short-drag-held');await settleUI();await shot('new-photo-short-drag-restored');
      await measure('new only photo swipe close',async()=>{await drag(195,420,0,190);await settleUI();});
      await shot('new-photo-swipe-return-card');
      // Only already-ready synthetic GET bytes, never create/draw. First
      // explicit mode switch discovers optional beta path, then mount it.
      const drawStart=report.drawingGets.length;
      await page.touchscreen.tap(344,40);await settleUI();await shot('new-ready-classic');
      await page.touchscreen.tap(330,40);await settleUI();await shot('new-ready-beta');
      const draws=report.drawingGets.slice(drawStart);
      report.behavior.push({kind:'ready drawing reads',reads:draws});
      if(!draws.some(d=>d.path===classicPath)||!draws.some(d=>d.path===betaPath))report.errors.push('Both ready drawing variants not explicitly mounted');
      await page.touchscreen.tap(205,40);await settleUI();await shot('new-ready-photo');
      const beforeSwipe=report.drawingGets.length;
      await measure('new only ready picture swipe left',async()=>{await drag(285,180,-125,0);await settleUI();});await shot('new-ready-swipe-next');
      await measure('new only ready picture swipe right',async()=>{await drag(105,180,125,0);await settleUI();});await shot('new-ready-swipe-back');
      report.behavior.push({kind:'ready picture swipe additional drawing GETs',count:report.drawingGets.length-beforeSwipe});
      if(report.drawingGets.length!==beforeSwipe)report.errors.push('Ready swipe caused another drawing GET');
      await page.touchscreen.tap(39,37);await settleUI();await shot('new-home-after-ready-modes');
      // Separate late-purpose exact synthetic building, initially no purpose;
      // release deterministic read during active physical scroll. No entry.
      readyFixture=false;lateEnabled=true;lateGate=new Promise(resolve=>{lateRelease=resolve});
      await typeSearch('Тестовый дом');await shot('new-late-suggestion');
      await page.touchscreen.tap(195,660);
      const lateStart=Date.now();while(!latePending&&Date.now()-lateStart<4000)await sleep(100);
      assert(latePending,'Late exact fixture read did not start');
      await sleep(600);await shot('new-late-seed-before');
      await drag(195,600,0,-190,false,'new-late-fact-while-scrolling',j=>{if(j===3){report.behavior.push({kind:'late fact released during active scroll',at:Date.now(),move:j});lateRelease();}});
      await settleUI();await shot('new-late-fact-after-idle');
      report.behavior.push({kind:'late purpose visual sequence complete'});
    }
    assert(report.mutations.length===0,'Unexpected write attempted in map benchmark');
  }catch(e){report.errors.push(e.stack||String(e));await shot('failure').catch(()=>{});}
  finally{
    fs.writeFileSync(path.join(out,label+'-'+runIndex+'.json'),JSON.stringify(report,null,2));
    console.log(JSON.stringify({label,version,runIndex,rows:report.rows,auth:report.auth,idle_home_stable:report.idle_home_stable,idle_house_stable:report.idle_house_stable,idle_photo_stable:report.idle_photo_stable,idle_search_closed_stable:report.idle_search_closed_stable,behavior:report.behavior,suggestGets:report.suggestGets,houseGets:report.houseGets,researchGets:report.researchGets,drawingGets:report.drawingGets,routeProof:report.routeProof,errors:report.errors,blocked:report.blocked,mutations:report.mutations}));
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
 const required=['idle home','open known card','idle card','scroll known card','open photo viewer','idle photo viewer','photo double zoom in','photo double zoom out','close photo viewer','close known card','search focus and suggestion','search cancel','idle search unfocused','search named suggestion select'];
 const newOnly=['new only photo swipe close','new only ready picture swipe left','new only ready picture swipe right'];
 if(reports.some(r=>!r.auth||r.mutations.length||r.blocked.length||r.errors.length||[...required,...(r.version.startsWith('7.2.')?newOnly:[])].some(name=>!r.rows.some(x=>x.scenario===name))||(r.version.startsWith('7.2.')&&!r.behavior.some(b=>b.kind==='late purpose visual sequence complete'))))process.exitCode=1;
})().catch(e=>{console.error(e);process.exitCode=1});
