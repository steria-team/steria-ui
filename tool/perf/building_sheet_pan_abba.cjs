// Controlled ABBA CPU/drawn-frame proxy for TЗ2 building-sheet B.
// Compare the original read-only building half-preview (7.9.1) with the
// new root building medium sheet, identical geometry and read-only fixture.
// Both use the same Moscow geometry map, OSM fixture tiles, Chrome flags,
// dimensions, gestures and deterministic backend. No live backend traffic.
const fs=require('fs'),path=require('path'),http=require('http'),assert=require('node:assert/strict');
const {chromium}=require('playwright');
const roots={A:path.resolve(process.argv[2]),B:path.resolve(process.argv[3])};
const out=path.resolve(process.argv[4]||'sheet-pan-abba');
fs.mkdirSync(out,{recursive:true});
const types={'.html':'text/html','.js':'text/javascript','.json':'application/json','.wasm':'application/wasm','.png':'image/png','.svg':'image/svg','.ttf':'font/ttf','.woff2':'font/woff2'};
const cors={'access-control-allow-origin':'*','access-control-allow-headers':'*','access-control-allow-methods':'GET,HEAD,OPTIONS'};
const city=(id,name,lat,lon)=>({id,name,lat,lon,zoom:16,footprints:true,bounds:[lon-.5,lat-.5,lon+.5,lat+.5],
  building_count:10,building_research_enabled:true,research_enabled:false,photo_search_enabled:false,auto_photo_enabled:false,illustration_enabled:false});
const catalog={cities:[city('spb','Санкт-Петербург',59.9343,30.3351),city('samui','Самуи',9.512,100.005),city('msk','Москва',55.75,37.62)]};
const polygon={type:'FeatureCollection',truncated:false,features:[{
  type:'Feature',id:'msk-osm-way-42',properties:{name:'Тестовый дом',address:'Улица, 1',source:'osm',has_info:true},
  geometry:{type:'Polygon',coordinates:[[[37.6196,55.7497],[37.6204,55.7497],[37.6204,55.7503],[37.6196,55.7503],[37.6196,55.7497]]]}}]};
const wait=ms=>new Promise(r=>setTimeout(r,ms));
const servers={};
async function serve(root){
 const srv=http.createServer((req,res)=>{
  const name=decodeURIComponent(new URL(req.url,'http://x').pathname);
  const file=path.resolve(root,'.'+(name==='/'?'/index.html':name));
  if(!file.startsWith(root+path.sep)||!fs.existsSync(file)||!fs.statSync(file).isFile())return res.writeHead(404).end();
  res.writeHead(200,{'content-type':types[path.extname(file)]||'application/octet-stream'});
  fs.createReadStream(file).pipe(res);
 });
 await new Promise(resolve=>srv.listen(0,'127.0.0.1',resolve));return srv;
}
function instrument(){
 window.__sheetPerf={frames:0,draws:0};
 let dirty=false;
 for(const klass of [window.WebGLRenderingContext,window.WebGL2RenderingContext]){
  if(!klass)continue;
  for(const name of ['drawArrays','drawElements','drawArraysInstanced','drawElementsInstanced','drawRangeElements']){
   const original=klass.prototype[name];if(!original)continue;
   klass.prototype[name]=function(...args){
    window.__sheetPerf.draws++;
    if(!dirty){dirty=true;window.__sheetPerf.frames++;setTimeout(()=>{dirty=false;},0);}
    return original.apply(this,args);
   };
  }
 }
}
async function run(which,design,index){
 const root=roots[which],srv=servers[which],url='http://127.0.0.1:'+srv.address().port+'/',origin=new URL(url).origin;
 const browser=await chromium.launch({executablePath:process.env.CHROME,args:['--use-angle=swiftshader','--enable-unsafe-swiftshader']});
 const requests=[],errors=[];
 try{
  const context=await browser.newContext({viewport:{width:390,height:844},deviceScaleFactor:3,
    locale:'ru-RU',reducedMotion:'no-preference',serviceWorkers:'block'});
  await context.addInitScript(instrument);
  await context.addInitScript(({design,catalog})=>{
   for(const [key,value] of Object.entries({'appearance.design':design,'appearance.themeMode':'light',
    'appearance.animations':true,'appearance.mapStyle':'osm','appearance.glassTint':0.5,
    'account.session':'local-fixture-owner','account.provider':'yandex','onboarding.seen':true,
    'release.seenVersion':'99.99.99','location.city':'msk','location.cities':JSON.stringify(catalog)}))
   if(localStorage.getItem('flutter.'+key)===null)localStorage.setItem('flutter.'+key,JSON.stringify(value));
  },{design,catalog});
  await context.route('**/*',async route=>{
   const req=route.request(),u=new URL(req.url()),method=req.method();
   if(u.origin===origin){if(!['GET','HEAD'].includes(method)){requests.push(method+' '+u.pathname);return route.abort();}return route.continue();}
   requests.push(method+' '+u.pathname+(u.pathname==='/v1/map/features'?u.search:''));
   if(method==='OPTIONS')return route.fulfill({status:204,headers:cors});
   if(!['GET','HEAD'].includes(method))return route.abort();
   if(['www.gstatic.com','fonts.gstatic.com','fonts.googleapis.com'].includes(u.hostname)&&!req.headers().authorization)return route.continue();
   switch(u.pathname){
    case '/v1/auth':return route.fulfill({json:{providers:['yandex']},headers:cors});
    case '/v1/auth/owner':return route.fulfill({json:{owner:true},headers:cors});
    case '/v1/cities':return route.fulfill({json:catalog,headers:cors});
    case '/v1/city/houses':return route.fulfill({json:{houses:[],total:0},headers:cors});
    case '/v1/map/features':return route.fulfill({json:polygon,headers:cors});
    case '/v1/feature/msk-osm-way-42':return route.fulfill({json:{city:'msk',id:'msk-osm-way-42',status:'known',house:{city_id:'msk',feature_id:'msk-osm-way-42',r_name:'Тестовый дом',r_adress:'Улица, 1',r_year:'1902–1904'}},headers:cors});
   }
   if(u.hostname==='tile.openstreetmap.org')return route.fulfill({path:path.join(roots.A,'icons/Icon-192.png'),headers:cors});
   return route.fulfill({status:404,headers:cors});
  });
  const page=await context.newPage();page.on('pageerror',e=>errors.push(e.message));
  const cdp=await context.newCDPSession(page),system=await browser.newBrowserCDPSession();
  await cdp.send('Accessibility.enable');await page.goto(url);
  const placeholder=page.locator('flt-semantics-placeholder');
  await placeholder.waitFor({state:'attached',timeout:15000}).catch(()=>{});
  if(await placeholder.count())await placeholder.evaluate(e=>{
   const rect=e.getBoundingClientRect();e.dispatchEvent(new MouseEvent('click',{bubbles:true,composed:true,cancelable:true,
     clientX:rect.left+rect.width/2,clientY:rect.top+rect.height/2}));
  });
  await wait(500);
  const ax=async()=> (await cdp.send('Accessibility.getFullAXTree')).nodes.filter(n=>!n.ignored&&n.name?.value);
  const find=async(regex)=> (await ax()).filter(n=>regex.test(n.name.value));
  const until=async(regex)=>{
   for(let i=0;i<80;i++){const n=await find(regex);if(n.length)return n.find(x=>x.role?.value==='button')||n[0];await wait(250);}
   throw Error('AX label unavailable: '+regex+' '+JSON.stringify((await ax()).map(n=>n.name.value)));
  };
  async function click(node){const {model}=await cdp.send('DOM.getBoxModel',{backendNodeId:node.backendDOMNodeId});
   const q=model.border;await page.mouse.click((q[0]+q[2]+q[4]+q[6])/4,(q[1]+q[3]+q[5]+q[7])/4);}
  const close=(await find(/^Закрыть поиск$/)).find(n=>n.role?.value==='button');
  if(close){await click(close);await wait(400);}
  await click(await until(/^Карта(?: Tab.*)?$/));await wait(1300);
  assert(requests.some(x=>x.startsWith('GET /v1/map/features?')&&x.includes('city=msk')),'same exact imported map');
  // Exact same physical polygon at the camera center, no card-entry action.
  await page.screenshot({path:path.join(out,design+'-'+which+'-'+index+'-map-before.png')});
  await page.mouse.click(195,design==='glass'?422:372);await wait(1100);
  await until(/^Подробнее$/);
  if(which==='B')await until(/Среднее положение/);
  await page.screenshot({path:path.join(out,design+'-'+which+'-'+index+'.png')});
  // Neither selector nor map preview is allowed to admit a real card.
  const sample=async()=>{
   const processInfo=(await system.send('SystemInfo.getProcessInfo')).processInfo;
   const sum=t=>processInfo.filter(p=>p.type===t).reduce((a,p)=>a+p.cpuTime*1000,0);
   return {...await page.evaluate(()=>window.__sheetPerf),gpu:sum('GPU'),renderer:sum('renderer')};
  };
  await wait(1000);
  const idleStart=await sample();await wait(2000);const idleEnd=await sample();
  await page.mouse.move(195,265);
  const mapReads=()=>requests.filter(x=>x.startsWith('GET /v1/map/features?'));
  const beforeMapReads=mapReads().length;
  const before=await sample(),start=Date.now();
  for(let j=0;j<4;j++){
   const direction=j%2===0?1:-1;
   const x=direction>0?195:260,y=direction>0?265:310;
   await page.mouse.move(x,y);await page.mouse.down();
   for(let i=1;i<=20;i++){await page.mouse.move(x+direction*i*3.25,y+direction*i*2.25);await wait(12);}
   await page.mouse.up();await wait(500);
  }
  await wait(900);
  const after=await sample();
  const frames=after.frames-before.frames,draws=after.draws-before.draws;
  const gpu=after.gpu-before.gpu,renderer=after.renderer-before.renderer;
  assert(frames>=12,'too few measured drawn frames');
  assert(!requests.some(x=>/^(POST|PUT|PATCH|DELETE) /.test(x)),'no mutation requests');
  assert(!requests.some(x=>/GET \/v1\/(illustration|building-research|house\/nearby|photo)/.test(x)),'no media/research/nearby in partial');
  assert(errors.length===0,'browser errors');
  // A map pan must preserve the already open preview, and change viewport.
  await until(/^Подробнее$/);if(which==='B')await until(/Среднее положение/);
  assert(mapReads().length>beforeMapReads,'map actually moved, not a hit on the sheet/status pane');
  return {design,which,index,idleFrames:idleEnd.frames-idleStart.frames,frames,draws,
    elapsedMs:Date.now()-start,gpuMs:gpu,rendererMs:renderer,
    combinedMsPerDrawnFrame:(gpu+renderer)/frames,requests,errors};
 }finally{await browser.close();}
}
(async()=>{
 servers.A=await serve(roots.A);servers.B=await serve(roots.B);
 const rows=[],summary=[];
 let failure;
 try{
  for(const design of ['glass','classic']){
   for(const [index,which] of ['A','B','B','A'].entries())rows.push(await run(which,design,index));
   const group=rows.filter(x=>x.design===design);
   const mean=which=>group.filter(x=>x.which===which).reduce((sum,x)=>sum+x.combinedMsPerDrawnFrame,0)/2;
   const a=mean('A'),b=mean('B'),ratio=b/a,idle=group.every(x=>x.idleFrames===0);
   summary.push({design,baselineMsPerDrawnFrame:a,candidateMsPerDrawnFrame:b,ratio,idle,pass:idle&&ratio<=1.10});
  }
 }catch(e){failure=String(e);console.error(e);}
 finally{
  servers.A.close();servers.B.close();
  fs.writeFileSync(path.join(out,'report.json'),JSON.stringify({rows,summary,failure},null,2));
  console.log(JSON.stringify({summary,rows:rows.map(({requests,...x})=>x),failure},null,2));
 }
 assert(!failure&&summary.length===2&&summary.every(x=>x.pass),'sheet ABBA gate (≤10%, idle zero)');
})().catch(error=>{console.error(error);process.exit(1)});
