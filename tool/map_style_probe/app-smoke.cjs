const {chromium}=require('playwright');
const {spawn}=require('child_process');
const fs=require('fs');
const assert=require('assert/strict');
const path=require('path');
const root=path.resolve(process.argv[2]);
const evidence=path.resolve(process.argv[3]||'app-evidence');
fs.mkdirSync(evidence,{recursive:true});
const cities=[
  ['spb','Санкт-Петербург',59.9343,30.3351,[29.4,59.55,31,60.25]],
  ['msk','Москва',55.7517,37.6178,[37,55.3,38,56]],
  ['bangkok','Бангкок',13.744,100.504,[100.3,13.5,100.8,14]],
  ['samui','Самуи',9.46582,100.04538,[99.89,9.4,100.13,9.62]],
  ['nyc','Нью-Йорк',40.75,-73.98,[-74.1,40.6,-73.8,40.9]]
].map(([id,name,lat,lon,bounds])=>({id,name,lat,lon,bounds,zoom:16,footprints:true,snapshot:'2026-12-29T00:00:00Z',building_count:100}));
const catalog={cities};
const appVersion=JSON.parse(fs.readFileSync(path.join(root,'version.json'),'utf8')).version;
const cases=[];
cases.push({style:'paper',design:'glass',theme:'light',city:'nyc',narrow:true});
cases.push({style:'plan',design:'classic',theme:'dark',city:'nyc',narrow:true});
cases.push({style:'paper',design:'glass',theme:'light',city:'msk'});
cases.push({style:'calm',design:'classic',theme:'light',city:'bangkok'});
cases.push({style:'paper',design:'classic',theme:'dark',city:'samui'});
cases.push({style:'paper',design:'glass',theme:'dark',city:'spb',offline:true});
for(const style of ['osm','paper','paper','osm','osm','paper','paper','osm']) cases.push({style,design:'glass',theme:'light',city:'spb',perf:true});
const cors={'access-control-allow-origin':'*','access-control-allow-headers':'Authorization,Content-Type,X-Steria-Intent','access-control-allow-methods':'GET,HEAD,OPTIONS','content-type':'application/json; charset=utf-8'};
const feature=(city,i)=>{const x=city.lon+(i-1)*.0002,y=city.lat;return {type:'Feature',id:city.id==='nyc'?'nyc-oti-'+(123+i):city.id+'-osm-way-'+(123+i),properties:{name:'Mock building '+i,address:'Mock address '+i,source:'OpenStreetMap',has_info:true,has_meaningful_info:i===0?true:i===1?false:null},geometry:{type:'Polygon',coordinates:[[[x-.000075,y-.000055],[x+.000075,y-.000055],[x+.000075,y+.000055],[x-.000075,y+.000055],[x-.000075,y-.000055]]]}}};
(async()=>{
 const server=spawn('python3',['-m','http.server','8766','--bind','127.0.0.1','--directory',root],{stdio:'ignore'});
 let browser;const results=[];
 try{
  await new Promise(r=>setTimeout(r,500));
  browser=await chromium.launch({executablePath:process.env.CHROME,headless:true,args:['--no-sandbox','--disable-dev-shm-usage','--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader']});
  for(const [index,c] of cases.entries()){
   const city=cities.find(x=>x.id===c.city);
   const context=await browser.newContext({viewport:{width:index===0||c.narrow?320:390,height:844},deviceScaleFactor:1,isMobile:true,hasTouch:true,locale:'ru-RU'});
   await context.addInitScript(({c,catalog,appVersion})=>{
      if(sessionStorage.getItem('style-fixture-seeded'))return;
      sessionStorage.setItem('style-fixture-seeded','1');
      const set=(key,value)=>localStorage.setItem('flutter.'+key,JSON.stringify(value));
      set('account.session','MOCK-OWNER-NOT-A-REAL-SESSION');
      set('account.provider','yandex');
      set('onboarding.seen',true);
      set('release.seenVersion',appVersion);
      set('appearance.design',c.design);set('appearance.animations',false);
      set('appearance.themeMode',c.theme);set('appearance.mapStyle',c.style);
      set('location.cities',JSON.stringify(catalog));set('location.city',c.city);
   },{c,catalog,appVersion});
   const errors=[], requests=[], bad=[], tile=[];
   await context.route('**/*',async route=>{
     const request=route.request(),u=new URL(request.url()),method=request.method();
     if(u.hostname==='map-style-fixture.invalid'){
       requests.push({path:u.pathname,method,city:u.searchParams.get('city')});
       if(method==='OPTIONS')return route.fulfill({status:204,headers:cors});
       if(method!=='GET'&&method!=='HEAD'){bad.push({path:u.pathname,method});return route.abort();}
       let body,status=200;
       if(u.pathname==='/v1/auth/owner')body={owner:request.headers()['authorization']==='Bearer MOCK-OWNER-NOT-A-REAL-SESSION'};
       else if(u.pathname==='/v1/auth')body={providers:['yandex']};
       else if(u.pathname==='/v1/cities')body=catalog;
       else if(u.pathname==='/v1/city/houses')body={houses:[],total:0,featured_houses:[]};
       else if(u.pathname==='/v1/map/features')body={features:[0,1,2].map(i=>feature(city,i)),truncated:false};
       else if(u.pathname==='/v1/version')body={version:'0.38.0'};
       else{body={};status=404;}
       return route.fulfill({status,headers:cors,body:JSON.stringify(body)});
     }
     if(/openfreemap\.org$|openstreetmap\.org$/.test(u.hostname)){
       if(request.headers().authorization){bad.push({host:u.hostname,method:'AUTH_HEADER'});return route.abort();}
       if(c.offline&&u.hostname.includes('openfreemap'))return route.abort();
       return route.continue();
     }
     if(['data:','blob:','about:'].includes(u.protocol)||u.hostname==='127.0.0.1'||u.hostname.endsWith('.gstatic.com')||u.hostname.endsWith('.googleapis.com'))return route.continue();
     // No real backend, provider or unexpected source may receive a request.
     bad.push({host:u.hostname,method});return route.abort();
   });
   const page=await context.newPage();
   page.on('response',r=>{const u=new URL(r.url());if(/openfreemap\.org$|openstreetmap\.org$/.test(u.hostname))tile.push({host:u.hostname,path:u.pathname,status:r.status()});});
   page.on('pageerror',e=>errors.push(e.message));
   const home='http://127.0.0.1:8766/';
   await page.goto(home,{waitUntil:'domcontentloaded'});
   await page.waitForTimeout(6500);
   const ownerConfirmed=requests.some(r=>r.path==='/v1/auth/owner');
   const beforeMap=requests.filter(r=>r.path==='/v1/map/features').length;
   const midpoint=page.viewportSize().width/2;
   for(const y of [808,820,794]){
     if(requests.filter(r=>r.path==='/v1/map/features').length>beforeMap)break;
     await page.touchscreen.tap(midpoint,y);
     await page.waitForTimeout(1700);
   }
   await page.waitForTimeout(6500);
   const name=`${index}-${c.design}-${c.theme}-${c.city}-${c.style}${c.offline?'-offline':''}`;
   await page.screenshot({path:path.join(evidence,name+'.png')});
   const actual=c.offline||c.style==='osm'?'raster':'vector';
   const fetched=tile.some(x=>x.status===200&&(actual==='vector'?x.host.includes('openfreemap')&&/planet.*pbf$/.test(x.path):x.host.includes('openstreetmap')));
   let narrowCheck=null;
   if(c.narrow){
     const cdp=await context.newCDPSession(page);
     await cdp.send('Accessibility.enable');
     const placeholder=page.locator('flt-semantics-placeholder');
     await placeholder.waitFor({state:'attached',timeout:15000}).catch(()=>{});
     if(await placeholder.count()) await placeholder.evaluate(e=>{const r=e.getBoundingClientRect();e.dispatchEvent(new MouseEvent('click',{bubbles:true,composed:true,cancelable:true,clientX:r.left+r.width/2,clientY:r.top+r.height/2}));});
     await page.waitForTimeout(500);
     const nodes=(await cdp.send('Accessibility.getFullAXTree')).nodes.filter(n=>!n.ignored&&n.name?.value);
     const names=['Доп. информация','Приблизить карту','Отдалить карту','NYC Open Data · OTI / LPC','OpenFreeMap','© OpenMapTiles','© OpenStreetMap'];
     const boxes={};
     for(const name of names){
       const node=nodes.find(n=>n.name.value===name&&n.role?.value==='button')||nodes.find(n=>n.name.value===name&&n.backendDOMNodeId);
       assert(node&&node.backendDOMNodeId,'Missing control '+name+'; '+nodes.map(n=>[n.role?.value,n.name?.value]).join('; '));
       const {model}=await cdp.send('DOM.getBoxModel',{backendNodeId:node.backendDOMNodeId});
       const q=model.border;
       boxes[name]={left:Math.min(q[0],q[2],q[4],q[6]),right:Math.max(q[0],q[2],q[4],q[6]),top:Math.min(q[1],q[3],q[5],q[7]),bottom:Math.max(q[1],q[3],q[5],q[7])};
     }
     for(const n of names){
       const b=boxes[n];
       assert(b.bottom-b.top>=44 && b.right-b.left>=44,'sub-44-point actual target '+n+' '+JSON.stringify(b));
     }
     for(const control of names.slice(0,3))for(const credit of names.slice(3)){
       const a=boxes[control],b=boxes[credit];
       assert(a.bottom<=b.top || a.top>=b.bottom || a.left>=b.right || a.right<=b.left,'overlap '+control+' '+credit+' '+JSON.stringify(boxes));
     }
     const b=boxes[names[0]];
     await page.mouse.click((b.left+b.right)/2,(b.top+b.bottom)/2);
     await page.waitForTimeout(500);
     const after=(await cdp.send('Accessibility.getFullAXTree')).nodes;
     const opened=after.some(n=>!n.ignored&&n.name?.value?.includes('Дополнительная информация'));
     assert(opened,'coverage sheet did not open from real hit target');
     await page.screenshot({path:path.join(evidence,name+'-coverage-sheet.png')});
     narrowCheck={nonIntersect:true,opened,boxes};
     await cdp.detach();
   }
   let performance=null;
   if(c.perf && fetched) {
     await page.evaluate(()=>{window.frames=[];let prev=performance.now();function sample(t){window.frames.push(t-prev);prev=t;if(window.frames.length<500)requestAnimationFrame(sample)}requestAnimationFrame(sample)});
     for(let j=0;j<4;j++){
       await page.mouse.move(175,430);await page.mouse.down();await page.mouse.move(220,465,{steps:12});await page.mouse.up();
       await page.mouse.move(220,465);await page.mouse.down();await page.mouse.move(175,430,{steps:12});await page.mouse.up();
     }
     await page.waitForTimeout(800);
     const frames=await page.evaluate(()=>window.frames||[]);const sorted=frames.slice().sort((a,b)=>a-b);
     performance={n:frames.length,p50:sorted[Math.floor(sorted.length/2)],p95:sorted[Math.floor(sorted.length*.95)],over33:frames.filter(n=>n>33.4).length};
   }
   const mapRequests=requests.filter(r=>r.path==='/v1/map/features').slice(beforeMap);
   const item={...c,ownerConfirmed,mapReads:mapRequests.length,mapCities:mapRequests.map(x=>x.city),actual,fetched,bad,errors,tile,performance,narrowCheck};
   results.push(item);fs.writeFileSync(path.join(evidence,'actual-app.json'),JSON.stringify(results,null,2));
   console.log(JSON.stringify({...item,tile:tile.length}));
   await context.close();
  }
  for(const r of results){assert(r.ownerConfirmed,'owner mock not called');assert(r.mapReads>0,'actual map tab did not open '+JSON.stringify(r));assert(r.mapCities.every(x=>x===r.city),'wrong city selected/queried '+JSON.stringify(r));assert(r.fetched,'no real expected basemap tiles '+JSON.stringify(r));assert.equal(r.bad.length,0,'unexpected backend/write/host');}
 }finally{if(browser)await browser.close();server.kill();}
})().catch(e=>{console.error(e);process.exitCode=1});
