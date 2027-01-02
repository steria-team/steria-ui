// Exact compiled production host, local-only. All maps/API responses mocked.
const fs = require('fs'), path = require('path'), http = require('http');
const assert = require('node:assert/strict');
const {chromium} = require('playwright');
const root = path.resolve(process.argv[2]), out = path.resolve(process.argv[3]);
fs.mkdirSync(out,{recursive:true});
const tile = fs.readFileSync(path.join(__dirname,'city-sheet-fixture-map.png'));
const types={'.html':'text/html','.js':'text/javascript','.json':'application/json','.wasm':'application/wasm','.png':'image/png','.svg':'image/svg','.ttf':'font/ttf','.woff2':'font/woff2'};
const server=http.createServer((req,res)=>{
 const name=decodeURIComponent(new URL(req.url,'http://x').pathname);
 const file=path.resolve(root,'.'+(name==='/'?'/index.html':name));
 if(!file.startsWith(root+path.sep)||!fs.existsSync(file)||!fs.statSync(file).isFile())return res.writeHead(404).end();
 res.writeHead(200,{'content-type':types[path.extname(file)]||'application/octet-stream'});
 fs.createReadStream(file).pipe(res);
});
const ids=['samui-place-osm-node-1367541218','samui-place-osm-way-361509815','samui-place-osm-node-1367541220','samui-place-osm-way-476938595','samui-place-osm-node-4258801490'];
const controls=['map-home-search','geo-nearby','geo-locate','map-credits','map-home-filters'];
const overlaps=(a,b)=>a[0]<b[2]&&a[2]>b[0]&&a[1]<b[3]&&a[3]>b[1];
const center=r=>[(r[0]+r[2])/2,(r[1]+r[3])/2];
const wait=ms=>new Promise(r=>setTimeout(r,ms));
(async()=>{
 await new Promise(r=>server.listen(0,'127.0.0.1',r));
 const origin='http://127.0.0.1:'+server.address().port;
 const browser=await chromium.launch({executablePath:process.env.CHROME,headless:true,
   args:['--no-sandbox','--use-angle=swiftshader','--enable-unsafe-swiftshader','--disable-dev-shm-usage']});
 const report=[];
 async function run(design,theme,width,scale){
  const name=[design,theme,width,scale].join('-'),height=844,bad=[],errors=[];
  const context=await browser.newContext({viewport:{width,height},deviceScaleFactor:1,locale:'ru-RU',reducedMotion:'reduce',serviceWorkers:'block'});
  await context.route('**/*',async route=>{
   const req=route.request(), uri=new URL(req.url());
   if(uri.origin===origin||['data:','blob:'].includes(uri.protocol)) return route.continue();
   if(uri.hostname==='tile.openstreetmap.org'&&req.method()==='GET')
    return route.fulfill({body:tile,contentType:'image/png',headers:{'access-control-allow-origin':'*'}});
   bad.push(req.method()+' '+uri.origin+uri.pathname);return route.abort();
  });
  const page=await context.newPage();page.on('pageerror',e=>errors.push(e.message));
  function check(r,state){
   assert.deepEqual(r.bad,[]);assert.deepEqual(r.errors,[]);assert.deepEqual(bad,[]);assert.deepEqual(errors,[]);
   assert.equal(r.states.scale,scale,'actual Flutter text scale');
   const b=r.boxes,status=b['map-status-pane'];
   assert(status,'status measurement');
   const inside=(rect,label)=>{
    assert(rect && rect[0]>=-0.5 && rect[1]>=-0.5 && rect[2]<=width+.5 && rect[3]<=height+.5,
      label+' outside viewport '+JSON.stringify(rect));
   };
   inside(status,'status');
   for(const key of controls){inside(b[key],key);assert(!overlaps(b[key],status),key+' overlaps status');}
   const placed=[];
   assert.deepEqual(r.clippedLabels,[],'full label text in real browser fonts');
   for(const id of ids){
    const pair=[];
    for(const prefix of ['map-overview-icon-','label-']){
     const k=prefix+id;inside(b[k],k);assert(!overlaps(b[k],status),k+' overlaps status');
     for(const control of controls)assert(!overlaps(b[k],b[control]),k+' overlaps '+control);
     for(const rect of placed)assert(!overlaps(b[k],rect),k+' overlaps another place');
     pair.push(b[k]);
    }
    placed.push(...pair);
   }
   assert(r.states.markerPaddingTop>=status[3]-2,'measured status clearance not reflected in markers');
   if(state!=='recovered'){
    const m=b.message,btn=b['map-basemap-retry'];inside(m,'message');inside(btn,'retry');
    assert(m[2]-m[0]>150,'message squeezed');assert(btn[3]-btn[1]>=43.5,'retry target too short');
    if(width===320||scale===1.7)assert(btn[1]>=m[3]-.5,'retry should be below text');
   }else assert(!b['map-basemap-retry'],'retry remains after recovery');
  }
  const sample=()=>page.evaluate(()=>JSON.parse(window.samuiBannerReport||'null'));
  const settle=async (predicate,label)=>{
   for(let i=0;i<150;i++){const r=await sample();if(r&&predicate(r))return r;await wait(120);}
   throw Error(label+' not settled '+JSON.stringify(await sample()));
  };
  const shot=async s=>{await page.mouse.move(1,1);await wait(200);await page.screenshot({path:path.join(out,name+'-'+s+'.png')});};
  try{
   await page.goto(origin+'/?'+new URLSearchParams({mode:'samui-banner',design,theme,scale}));
   const failed=await settle(r=>r.states.message==='Новый стиль карты сейчас недоступен'&&r.states.retryEnabled===true&&r.states.camera&&r.boxes['map-status-pane'],'failed');
   await wait(450);const before=await sample();check(before,'failed');await shot('failed');
   const retry=center(before.boxes['map-basemap-retry']);await page.mouse.click(...retry);
   const inflight=await settle(r=>r.states.retryEnabled===false&&r.loads===2,'retrying');
   check(inflight,'retrying');await shot('retrying');
   await page.mouse.click(...center(inflight.boxes['map-basemap-retry']));await wait(300);
   assert.equal((await sample()).loads,2,'single-flight retry');
   await page.evaluate(()=>window.completeSamuiStyle());
   await settle(r=>!r.boxes['map-basemap-retry']&&r.loads===2&&r.states.camera,'recovered');
   await wait(450);const after=await sample();check(after,'recovered');await shot('recovered');
   for(const r of [inflight,after]){
    assert.deepEqual(r.states.camera,before.states.camera,'camera reset');
    assert.equal(r.states.selection,before.states.selection,'filter reset');
    assert.equal(r.states.selectedId,before.states.selectedId,'selection reset');
   }
   // The actual on-screen control opens the accessible list independently of
   // the coordinate canvas. No place identity goes to a building API.
   await page.mouse.click(...center(after.boxes['map-home-filters']));
   const opened=await settle(r=>r.boxes['map-filter-sheet-body'],'filters');
   const body=opened.boxes['map-filter-sheet-body'];
   let row=opened.boxes['map-filter-places'];
   for(let n=0;n<20&&(!row||row[1]<body[1]||row[3]>Math.min(body[3],height));n++){
    await page.mouse.move(...center(body));await page.mouse.wheel(0,200);await wait(260);
    row=(await sample()).boxes['map-filter-places'];
   }
   assert(row&&row[1]>=body[1]-.5&&row[3]<=Math.min(body[3],height)+.5,'places row inaccessible after filtering');
   await page.mouse.click(...center(row));
   const final=await settle(r=>ids.every(id=>r.boxes['overview-place-list-'+id]),'five accessible list rows');
   await shot('places');
   assert(!final.reads.some(x=>x.includes('samui-place-')),'place became building API target');
   const record={name,before,inflight,after,bad,errors};report.push(record);console.log('PASS',name);
  }catch(e){await shot('failure').catch(()=>{});report.push({name,error:e.message,last:await sample().catch(()=>null),bad,errors});console.error(name,e.message);throw e;}
  finally{await context.close();fs.writeFileSync(path.join(out,'report.json'),JSON.stringify(report,null,2));}
 }
 try{for(const design of ['glass','classic'])for(const theme of ['light','dark'])for(const width of [320,390])for(const scale of [1,1.7])await run(design,theme,width,scale);}
 finally{await browser.close();await new Promise(r=>server.close(r));}
})().catch(e=>{console.error(e);process.exitCode=1;});
