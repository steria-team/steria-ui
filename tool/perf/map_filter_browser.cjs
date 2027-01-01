// Stock built Flutter web. Exact UI, mocked authenticated backend, no production
// session or paid calls. OFM only for a bounded visual matrix; performance
// comparison uses the same deterministic raster tile and fixture geometry.
const fs=require('fs'),path=require('path'),http=require('http'),assert=require('node:assert/strict');
const {chromium}=require('playwright');
const candidate=path.resolve(process.argv[2]||'build/web');
const previous=path.resolve(process.argv[3]||candidate);
const out=path.resolve(process.argv[4]||'map-filter-browser');
fs.mkdirSync(out,{recursive:true});
const tile=fs.readFileSync(path.join(__dirname,'city-sheet-fixture-map.png'));
const types={'.html':'text/html','.js':'text/javascript','.json':'application/json','.wasm':'application/wasm','.png':'image/png','.svg':'image/svg','.ttf':'font/ttf','.woff2':'font/woff2'};
const serve=async(root)=>{
 const server=http.createServer((req,res)=>{
  const p=decodeURIComponent(new URL(req.url,'http://x').pathname);
  const file=path.resolve(root,'.'+(p==='/'?'/index.html':p));
  if(!file.startsWith(root+path.sep)||!fs.existsSync(file)||!fs.statSync(file).isFile())return res.writeHead(404).end();
  res.writeHead(200,{'content-type':types[path.extname(file)]||'application/octet-stream'});fs.createReadStream(file).pipe(res);
 });
 await new Promise(r=>server.listen(0,'127.0.0.1',r));
 return {url:'http://127.0.0.1:'+server.address().port+'/',server};
};
const city={id:'spb',name:'Санкт-Петербург',lat:59.9343,lon:30.3351,zoom:16,footprints:true,
  bounds:[29.4,59.55,31,60.25],building_count:120,snapshot:'2026-12-29T00:00:00Z'};
const catalog={cities:[city,{...city,id:'msk',name:'Москва',lat:55.7517,lon:37.6178,bounds:[37,55.3,38,56]}]};
const feature=(i,ct,unknown)=> {
 const x=ct.lon+(i%8-3.5)*.00053,y=ct.lat+(Math.floor(i/8)-2.5)*.00032;
 return {type:'Feature',id:ct.id+'-osm-way-'+(123456+i),properties:{name:'Тестовый дом '+i,address:'Тестовый адрес '+i,
   source:'OpenStreetMap',has_info:true,has_meaningful_info:unknown&&i%3===2?null:i%2===0},
   geometry:{type:'Polygon',coordinates:[[[x-.00016,y-.00009],[x+.00016,y-.00009],[x+.00016,y+.00009],[x-.00016,y+.00009],[x-.00016,y-.00009]]]}};
};
const cors={'access-control-allow-origin':'*','access-control-allow-headers':'*','access-control-allow-methods':'GET,HEAD,OPTIONS'};
const wait=ms=>new Promise(r=>setTimeout(r,ms));
(async()=>{
 const before=await serve(previous),after=await serve(candidate);
 const browser=await chromium.launch({executablePath:process.env.CHROME,headless:true,args:['--no-sandbox','--use-angle=swiftshader','--enable-unsafe-swiftshader','--disable-dev-shm-usage']});
 const report=[];
 const system=await browser.newBrowserCDPSession();
 const cpu=async()=>{const {processInfo}=await system.send('SystemInfo.getProcessInfo');const sum=type=>processInfo.filter(p=>p.type===type).reduce((a,p)=>a+p.cpuTime*1000,0);return {gpu:sum('GPU'),page:sum('renderer')}};
 async function run({name,design,theme,width=393,height=852,style='paper',unknown=false,truncated=false,base=false,perf=false}){
  const url=base?before.url:after.url, origin=new URL(url).origin;
  const context=await browser.newContext({viewport:{width,height},deviceScaleFactor:1,locale:'ru-RU',reducedMotion:'reduce',serviceWorkers:'block'});
  const network=[],bad=[],errors=[];
  await context.addInitScript(({catalog,design,theme,style})=>{
   const prefs={'appearance.design':design,'appearance.themeMode':theme,'appearance.animations':false,
     'appearance.mapStyle':style,'account.session':'local-fixture-owner','account.provider':'yandex',
     'onboarding.seen':true,'release.seenVersion':'99.99.99','location.city':'spb','location.cities':JSON.stringify(catalog)};
   for(const [key,value] of Object.entries(prefs))if(localStorage.getItem('flutter.'+key)===null)localStorage.setItem('flutter.'+key,JSON.stringify(value));
  },{catalog,design,theme,style});
  await context.route('**/*',async route=>{
   const req=route.request(),u=new URL(req.url()),method=req.method();
   if(u.origin===origin)return route.continue();
   if(method==='OPTIONS')return route.fulfill({status:204,headers:cors});
   if(!['GET','HEAD'].includes(method)){bad.push(method+' '+u.pathname);return route.abort();}
   if(u.hostname.endsWith('.gstatic.com')||u.hostname.endsWith('.googleapis.com'))return route.continue();
   if(u.hostname==='tile.openstreetmap.org')return route.fulfill({body:tile,contentType:'image/png',headers:cors});
   if(u.hostname.endsWith('.openfreemap.org')){
     if(req.headers().authorization){bad.push('AUTH '+u.hostname);return route.abort();}
     return route.continue();
   }
   network.push(method+' '+u.pathname+(u.pathname==='/v1/map/features'?u.search:''));
   switch(u.pathname){
    case '/v1/auth':return route.fulfill({json:{providers:['yandex']},headers:cors});
    case '/v1/auth/owner':return route.fulfill({json:{owner:true},headers:cors});
    case '/v1/cities':return route.fulfill({json:catalog,headers:cors});
    case '/v1/city/houses':return route.fulfill({json:{houses:[],total:0},headers:cors});
    case '/v1/map/features':{
     const ct=catalog.cities.find(c=>c.id===u.searchParams.get('city'))||city;
     return route.fulfill({json:{type:'FeatureCollection',truncated,features:Array.from({length:48},(_,i)=>feature(i,ct,unknown))},headers:cors});
    }
    case '/v1/version':return route.fulfill({json:{version:'0.40.0'},headers:cors});
   }
   return route.fulfill({status:404,headers:cors});
  });
  await context.addInitScript(()=>{
   window.perf={frames:0,draws:0};let dirty=false;
   for(const type of [WebGLRenderingContext,WebGL2RenderingContext])
    for(const key of ['drawArrays','drawElements','drawArraysInstanced','drawElementsInstanced','drawRangeElements']){
     const original=type.prototype[key];if(!original)continue;
     type.prototype[key]=function(...args){window.perf.draws++;if(!dirty){dirty=true;window.perf.frames++;setTimeout(()=>dirty=false,0)}return original.apply(this,args)};
    }
  });
  const page=await context.newPage();page.on('pageerror',e=>errors.push(e.message));
  const cdp=await context.newCDPSession(page);await cdp.send('Accessibility.enable');
  const nodes=async()=> (await cdp.send('Accessibility.getFullAXTree')).nodes.filter(n=>!n.ignored&&n.name?.value);
  const find=async(regex)=> (await nodes()).filter(n=>regex.test(n.name.value));
  const get=async(regex,role)=>{
   for(let i=0;i<60;i++){
    const a=await find(regex);
    const n=role?a.find(n=>n.role?.value===role):a.find(n=>['button','switch','checkbox'].includes(n.role?.value))||a[0];
    if(n)return n;await wait(150);
   }
   throw Error('AX missing '+regex+' role '+role+' '+(await nodes()).map(n=>[n.role?.value,n.name?.value]).join('; '));
  };
  const rect=async n=>{
   const {model}=await cdp.send('DOM.getBoxModel',{backendNodeId:n.backendDOMNodeId});const q=model.border;
   return {left:Math.min(q[0],q[2],q[4],q[6]),right:Math.max(q[0],q[2],q[4],q[6]),top:Math.min(q[1],q[3],q[5],q[7]),bottom:Math.max(q[1],q[3],q[5],q[7])};
  };
  const click=async n=>{const r=await rect(n);await page.mouse.click(Math.min(width-3,Math.max(3,(r.left+r.right)/2)),Math.min(height-3,Math.max(3,(r.top+r.bottom)/2)));return r};
  const shot=async label=>{await page.mouse.move(1,1);await wait(100);await page.screenshot({path:path.join(out,name+'-'+label+'.png')})};
  const mapReads=()=>network.filter(x=>x.startsWith('GET /v1/map/features?')).length;
  try {
   await page.goto(url);
   const placeholder=page.locator('flt-semantics-placeholder');
   await placeholder.waitFor({state:'attached',timeout:15000}).catch(()=>{});
   if(await placeholder.count())await placeholder.evaluate(e=>{
    const r=e.getBoundingClientRect();e.dispatchEvent(new MouseEvent('click',{bubbles:true,composed:true,cancelable:true,clientX:r.left+r.width/2,clientY:r.top+r.height/2}));
   });
   await wait(400);
   const close=(await find(/^Закрыть поиск$/)).find(n=>n.role?.value==='button');if(close){await click(close);await wait(350)}
   await click(await get(/^Карта(?: Tab.*)?$/,'button'));await wait(style==='paper'?6500:1400);
   assert(network.some(x=>x.startsWith('GET /v1/map/features?')&&new URLSearchParams(x.split('?')[1]).get('city')==='spb'),'actual SPB map request');
   const initial=mapReads();
   if(perf){
    const start={...(await page.evaluate(()=>window.perf)),...(await cpu())};const begin=Date.now();
    await page.evaluate(()=>{window.frames=[];let prev=performance.now();function sample(t){window.frames.push(t-prev);prev=t;if(window.frames.length<500)requestAnimationFrame(sample)}requestAnimationFrame(sample)});
    for(let j=0;j<4;j++){
     await page.mouse.move(175,430);await page.mouse.down();await page.mouse.move(220,465,{steps:12});await page.mouse.up();
     await page.mouse.move(220,465);await page.mouse.down();await page.mouse.move(175,430,{steps:12});await page.mouse.up();
    }
    await wait(800);
    const frame=await page.evaluate(()=>window.frames||[]);const sorted=frame.slice().sort((a,b)=>a-b);
    const end={...(await page.evaluate(()=>window.perf)),...(await cpu())};const seconds=(Date.now()-begin)/1000;
    const draws=end.draws-start.draws,actualFrames=end.frames-start.frames;
    const performance={n:frame.length,p50:sorted[Math.floor(sorted.length/2)],p95:sorted[Math.floor(sorted.length*.95)],over33:frame.filter(n=>n>33.4).length,seconds,draws,actualFrames,
      gpuMs:end.gpu-start.gpu,rendererMs:end.page-start.page,cpuMsPerSecond:((end.gpu-start.gpu)+(end.page-start.page))/seconds};
    const row={name,base,perf:performance,mapReads:mapReads(),bad,errors};report.push(row);console.log(JSON.stringify(row));return;
   }
   const withInfo=await get(/^Со сведениями, не выбрано$/,'button');
   const chipRect=await rect(withInfo);assert(chipRect.bottom-chipRect.top>=43.5,'actual chip target');
   await click(withInfo);await wait(300);
   const selected=await get(/^Со сведениями, выбрано$/,'button');
   const selectionProperties=selected.properties||[];
   assert(selected.name.value.includes('выбрано')&&!selected.name.value.includes('не выбрано'),'selected pill not announced '+JSON.stringify(selectionProperties));
   if(width===320){
    const peek=await rect(await get(/^Без сведений, не выбрано$/,'button'));
    assert(peek.left<width-5,'320 filter row must visibly preview the next category: '+JSON.stringify(peek));
   }
   await shot('chips-selected');
   const opener=await get(/^Фильтры(?: 1)?$/,'button');const box=await click(opener);
   assert(box.bottom-box.top>=43.5,'actual filters target');await wait(450);
   const handles=async()=> (await find(/Среднее положение.*фильтры|Полное положение.*фильтры/i)).filter(n=>n.role?.value==='button');
   if(height>=480){for(let i=0;i<8;i++)await page.mouse.click((box.left+box.right)/2,(box.top+box.bottom)/2);await wait(200);}
   await shot('sheet-open');
   let handleNodes=await handles();assert.equal(handleNodes.length,1,'one actionable filter sheet handle '+JSON.stringify(handleNodes.map(n=>[n.role?.value,n.name?.value])));
   if(height<480){await click(handleNodes[0]);await wait(500);assert.equal((await handles()).length,0,'single landscape detent grip closes');await click(await get(/^Фильтры(?: 1)?$/,'button'));await wait(500);handleNodes=await handles();assert.equal(handleNodes.length,1,'reopen landscape sheet');}
   const show=await get(/^Показать: (16|24)$/,'button');const showRect=await rect(show);
   assert(showRect.bottom-showRect.top>=43.5,'actual show target');
   await shot('sheet-selected');
   const switchOut=await get(/^Без сведений.*Пока только|^Без сведений$/);
   // The row and sheet share labels; choose the switch semantics, not a
   // partially visible category pill on the map.
   const switchNodes=(await find(/Без сведений/)).filter(n=>n.role?.value==='switch'||n.role?.value==='checkbox');
   const row=switchNodes[0]||switchOut;
   await click(row);await wait(350);
   await get(/^Показать: (32|48)$/,'button');
   assert.equal(mapReads(),initial,'filter toggles emitted no map GET');
   await click(await get(/^Сбросить$/,'button'));await wait(300);
   await get(/^Показать: 48$/,'button');
   await shot('sheet-reset');
   await click(await get(/^Показать: 48$/,'button'));await wait(500);
   assert.equal((await handles()).length,0,'show dismissed');
   assert.equal(mapReads(),initial,'filter sheet actions emitted no map GET');
   await click(await get(/^Фильтры$/,'button'));await wait(450);
   await click(await get(/Объекты в этой области/));await wait(650);
   assert((await find(/Тестовый дом/)).length>0,'loaded list stays exact');
   await page.keyboard.press('Escape');await wait(450);
   assert.equal(mapReads(),initial,'list opened without map GET');
   assert.equal(bad.length,0);assert.equal(errors.length,0);
   const rowReport={name,design,theme,width,height,unknown,truncated,mapReads:mapReads(),bad,errors,chipRect,showRect};
   report.push(rowReport);console.log(JSON.stringify(rowReport));
  }finally{await context.close();fs.writeFileSync(path.join(out,'report.json'),JSON.stringify(report,null,2))}
 }
 try{
  for(const [design,theme] of [['glass','light'],['classic','dark'],['glass','dark'],['classic','light']]){
   await run({name:design+'-'+theme+'-393',design,theme,unknown:false});
  }
  await run({name:'glass-light-320-unknown-truncated',design:'glass',theme:'light',width:320,unknown:true,truncated:true});
  await run({name:'classic-dark-wide',design:'classic',theme:'dark',width:850,height:460,unknown:true,truncated:true,style:'osm'});
  for(const [i,base] of [true,false,false,true,true,false,false,true].entries())await run({name:'perf-'+i,design:'glass',theme:'light',style:'osm',base,perf:true});
 }finally{await browser.close();before.server.close();after.server.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
