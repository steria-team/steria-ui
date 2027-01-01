// Stock Chromium acceptance of the actual Flutter release build, TЗ2 B.
// Build with: flutter build web --release --no-wasm-dry-run --dart-define=STERIA_API_URL=https://steria-fixture.invalid
// No production credentials, data, provider requests, or paid actions. All writes below are intercepted locally, never forwarded.
// The synthetic house/illustration PNGs are deliberately not actual archival photos; the comparison is layout, not factual accuracy.
const fs=require('fs'), path=require('path'), http=require('http'), crypto=require('crypto'), assert=require('node:assert/strict');
const {chromium}=require('playwright');
const root=path.resolve(process.argv[2]||'build/web'), out=path.resolve(process.argv[3]||'building-sheet-browser');
const fixtureHost='steria-fixture.invalid';
fs.mkdirSync(out,{recursive:true});
const mime={'.html':'text/html','.js':'text/javascript','.json':'application/json','.wasm':'application/wasm','.png':'image/png','.svg':'image/svg','.ttf':'font/ttf','.woff2':'font/woff2'};
const server=http.createServer((req,res)=>{const name=decodeURIComponent(new URL(req.url,'http://local').pathname);const file=path.resolve(root,'.'+(name==='/'?'/index.html':name));if(!['GET','HEAD'].includes(req.method)||!file.startsWith(root+path.sep)||!fs.existsSync(file)||!fs.statSync(file).isFile())return res.writeHead(404).end();res.writeHead(200,{'content-type':mime[path.extname(file)]||'application/octet-stream'});fs.createReadStream(file).pipe(res);});
const asset=n=>fs.readFileSync(path.join(__dirname,n));
const tile=asset('city-sheet-fixture-map.png'),photo=asset('building-sheet-fixture-photo.png'),drawing=asset('building-sheet-fixture-drawing.png');
const city=(id,name,lat,lon)=>({id,name,lat,lon,zoom:16,footprints:true,bounds:[lon-.5,lat-.5,lon+.5,lat+.5],building_count:10,snapshot:'2026-12-31',building_research_enabled:true,research_enabled:true,purpose_search_enabled:true,illustration_enabled:true,photo_search_enabled:false,auto_photo_enabled:false});
const cities={cities:[city('spb','Санкт-Петербург',59.9343,30.3351),city('samui','Самуи',9.512,100.005),city('msk','Москва',55.75,37.62),city('bangkok','Бангкок',13.75,100.5),city('nyc','Нью-Йорк',40.75,-73.98)]};
const hash=x=>crypto.createHash('sha256').update(x).digest('hex').slice(0,16);
const wpx=256*2**16, rad=Math.PI/180;
const world=(lat,lon)=>({x:(lon+180)/360*wpx,y:(1-Math.log(Math.tan(lat*rad)+1/Math.cos(lat*rad))/Math.PI)/2*wpx});
const unworld=(x,y)=>({lon:x/wpx*360-180,lat:Math.atan(Math.sinh(Math.PI*(1-2*y/wpx)))/rad});
function point(c,dx,dy){const xy=world(c.lat,c.lon);return unworld(xy.x+dx,xy.y+dy);}
const definitions=[{key:'a',dx:-95,dy:-130,name:'Дом Зингера',address:'Невский проспект, 28',year:'1902–1904',style:'Модерн',architect:'Сюзор П. Ю.',photo:true},{key:'b',dx:48,dy:-166,name:'Запоздавший дом',address:'Тестовая улица, 13',year:'1847',style:'Классицизм',architect:'Тестовый архитектор',photo:false},{key:'c',dx:-12,dy:-90,name:'Пример здания',address:'Тестовая улица, 23',year:'1912',style:'Модерн',architect:'Тестовый архитектор',photo:false}];
const fixture=new Map();
for(const c of cities.cities){for(const [i,d] of definitions.entries()){
 const loc=point(c,d.dx,d.dy), id=`${c.id}-osm-way-${900001+i}`;
 const name=c.id==='msk'?['Московский дом','Запоздавший московский дом','Московский пример'][i]:d.name;
 const address=c.id==='msk'?`Тестовая улица, ${i+1}`:d.address;
 const legacy=hash(`${address}|${loc.lat.toFixed(6)}|${loc.lon.toFixed(6)}`),media=c.id==='spb'?legacy:`${c.id}-${hash(c.id+'/'+id)}`;
 const identity=c.id==='spb'?legacy:id;
 const fact=value=>({value,confidence:'verified',sources:[{value,confidence:'verified',source:{title:'Локальный тест',url:'https://example.invalid/fixture'}}]});
 const facts={name:fact(name),address:fact(address),years:fact(d.year),style:fact(d.style),architect:fact(d.architect),purpose:fact('Музей')};
 const params=c.id==='spb'?'':`?city=${c.id}&feature_id=${id}`;
 const house={city_id:c.id,feature_id:id,r_name:name,r_adress:address,r_years_string:d.year,r_style:d.style,r_architect:d.architect,lat:loc.lat,lon:loc.lon,building_facts:facts,illustration:`/v1/illustration/${media}${params}`,illustration_beta:`/v1/illustration/${media}/beta${params}`,illustration_approximate:`/v1/illustration/${media}/approximate${params}`,illustration_approximate_available:true,
 ...(d.photo?{photo:{url:`/v1/photo/${media}`,page:'https://commons.wikimedia.org/wiki/File:Fixture.png',author:'Локальная синтетическая схема',license:'CC0'}}:{})};
 fixture.set(id,{...d,...loc,id,identity,media,name,address,city:c.id,house,facts,feature:{type:'Feature',id,properties:{name,address,source:'fixture',has_info:true,has_meaningful_info:true},geometry:{type:'Point',coordinates:[loc.lon,loc.lat]}}});
}}
const feature=(city,key)=>[...fixture.values()].find(v=>v.city===city&&v.key===key);
const cors={'access-control-allow-origin':'*','access-control-allow-headers':'*','access-control-allow-methods':'GET,HEAD,POST,OPTIONS'};
const sleep=ms=>new Promise(r=>setTimeout(r,ms));
const dimensions=q=>({q,width:Math.max(q[0],q[2],q[4],q[6])-Math.min(q[0],q[2],q[4],q[6]),height:Math.max(q[1],q[3],q[5],q[7])-Math.min(q[1],q[3],q[5],q[7])});
const escapeRe=s=>s.replace(/[.*+?^${}()|[\]\\]/g,'\\$&');
const label=s=>new RegExp(`^${escapeRe(s)}$`);
const position=/(Короткое|Среднее|Полное) положение/;
const mediaRequest=r=>/\/v1\/(photo|illustration)\//.test(r.path);
const writeRequest=r=>!['GET','HEAD','OPTIONS'].includes(r.method);
const detailRequest=r=>/^\/v1\/feature\/[^/]+$/.test(r.path);
const entryRequest=r=>r.method==='POST'&&/^\/v1\/building-research\/[^/]+\/entry$/.test(r.path);
const illustrationWrite=r=>r.method==='POST'&&/^\/v1\/illustration\//.test(r.path);
(async()=>{
 assert(fs.existsSync(path.join(root,'index.html')),'release build missing');
 await new Promise(r=>server.listen(0,'127.0.0.1',r));const url=`http://127.0.0.1:${server.address().port}/`, origin=new URL(url).origin;
 const browser=await chromium.launch({executablePath:process.env.CHROME||undefined,args:['--use-angle=swiftshader','--enable-unsafe-swiftshader']});const report=[];
 try {for(const [design,theme] of [['glass','light'],['glass','dark'],['classic','light'],['classic','dark']]){
 const network=[],errors=[],targets=[],checks=[],visualIssues=[],unauthorized=[],entered=new Set(),draws=new Map();let permittedEntry=null,permittedDraw=null,slowId=null,slowGate=null,releaseSlow=null,readyDrawing=false,currentStep='boot';
 const context=await browser.newContext({viewport:{width:393,height:852},deviceScaleFactor:1,locale:'ru-RU',reducedMotion:'no-preference',serviceWorkers:'block'});
 try {
 await context.addInitScript(({design,theme,cities})=>{const prefs={'appearance.design':design,'appearance.themeMode':theme,'appearance.animations':true,'appearance.mapStyle':'osm','account.session':'local-fixture-owner','account.provider':'yandex','onboarding.seen':true,'release.seenVersion':'99.99.99','location.city':'spb','location.cities':JSON.stringify(cities)};for(const [key,value] of Object.entries(prefs))if(localStorage.getItem('flutter.'+key)===null)localStorage.setItem('flutter.'+key,JSON.stringify(value));},{design,theme,cities});
 await context.route('**/*',async route=>{
  const req=route.request(),u=new URL(req.url()),method=req.method(),r={method,path:u.pathname,query:u.search,step:currentStep,t:Date.now()};
  if(u.origin===origin&&['GET','HEAD'].includes(method))return route.continue();
  if(['www.gstatic.com','fonts.gstatic.com','fonts.googleapis.com'].includes(u.hostname)&&['GET','HEAD'].includes(method)&&!req.headers().authorization)return route.continue();
  if(u.hostname==='tile.openstreetmap.org'&&method==='GET')return route.fulfill({body:tile,contentType:'image/png',headers:cors});
  network.push(r);
  if(u.hostname!==fixtureHost){unauthorized.push(`${method} ${u.hostname}${u.pathname}`);return route.abort();}
  if(method==='OPTIONS')return route.fulfill({status:204,headers:cors});
  const json=(v,status=200)=>route.fulfill({status,json:v,headers:cors});
  if(writeRequest(r)){
   const entry=entryRequest(r),draw=illustrationWrite(r),wanted=entry?permittedEntry:draw?permittedDraw:null;
   if(!wanted||u.pathname!==wanted||method!=='POST'||req.headers()['x-steria-intent']!==(entry?'card-open':'explicit-search')||req.headers().authorization!=='Bearer local-fixture-owner'){
    unauthorized.push(`Unexpected write ${method} ${u.pathname}, phase=${currentStep}`);return route.fulfill({status:403,headers:cors});
   }
   if(entry){if(entered.has(u.pathname))unauthorized.push('Repeated entry '+u.pathname);entered.add(u.pathname);permittedEntry=null;}
   if(draw){if(draws.has(u.pathname))unauthorized.push('Repeated explicit drawing '+u.pathname);draws.set(u.pathname,true);permittedDraw=null;}
  }
  switch(u.pathname){case '/v1/auth':return json({providers:['yandex']});case '/v1/auth/owner':return json({owner:true});case '/v1/cities':return json(cities);case '/v1/city/houses':return json({houses:[],total:0});case '/v1/map/features':return json({type:'FeatureCollection',truncated:false,features:[...fixture.values()].filter(f=>f.city===u.searchParams.get('city')).map(f=>f.feature)});}
  if(detailRequest(r)){const id=u.pathname.split('/').at(-1),f=fixture.get(id);if(!f)return json({},404);if(id===slowId&&slowGate)await slowGate;return json({city:f.city,id:f.id,status:'known',name:f.name,address:f.address,lat:f.lat,lon:f.lon,house:f.house});}
  if(/^\/v1\/building-research\//.test(u.pathname)){
   const identity=u.pathname.split('/')[3],f=[...fixture.values()].find(x=>x.identity===identity&&x.city===u.searchParams.get('city'));
   if(!f)return json({},404);const complete=entered.has(`/v1/building-research/${identity}/entry`);
   return json({city:f.city,id:f.identity,requested_id:f.identity,status:'known',accuracy:u.searchParams.get('accuracy'),building_facts:f.facts,found_fields:Object.keys(f.facts),missing_fields:[],search_available:false,entry_available:!complete,free_status:complete?'known':'not_tried',auto_status:complete?'completed':'not_tried',auto_image_status:complete?'disabled':'not_tried',quota:{owner:true,remaining:3,global_remaining:10}});
  }
  if(/^\/v1\/photo\//.test(u.pathname)&&method==='GET')return route.fulfill({body:photo,contentType:'image/png',headers:cors});
  if(/^\/v1\/illustration\/[a-zA-Z0-9_-]+(?:\/(?:beta|approximate))?$/.test(u.pathname)){
   if(method==='POST')return json({stage:'studying'},202);
   if(draws.has(u.pathname)||(u.pathname.endsWith('/beta')&&draws.has(u.pathname.slice(0,-5)))){return readyDrawing?route.fulfill({body:drawing,contentType:'image/png',headers:cors}):json({stage:'studying'},202);}
   return route.fulfill({status:204,headers:cors});
  }
  // Purpose, surroundings, admin and other optional GETs are deliberately empty/unavailable. They never hit the network.
  return route.fulfill({status:404,headers:cors});
 });
 const page=await context.newPage(),cdp=await context.newCDPSession(page);await cdp.send('Accessibility.enable');page.on('pageerror',e=>errors.push(e.message));
 const ax=async()=> (await cdp.send('Accessibility.getFullAXTree')).nodes.filter(n=>!n.ignored&&n.name?.value);
 const nodes=async(re)=> (await ax()).filter(n=>re.test(n.name.value));
 const until=async(pred,message,ms=12000)=>{const deadline=Date.now()+ms;while(Date.now()<deadline){const value=await pred();if(value)return value;await sleep(70);}throw Error(message);};
 const locate=async(re,role)=>until(async()=>{const ns=(await nodes(re)).filter(n=>!role||n.role?.value===role);return ns.find(n=>n.role?.value==='button')||ns[0];},'AX not found '+re);
 const rect=async(n)=>dimensions((await cdp.send('DOM.getBoxModel',{backendNodeId:n.backendDOMNodeId})).model.border);
 const center=async(n)=>{const {q}=await rect(n);return {x:(q[0]+q[2]+q[4]+q[6])/4,y:(q[1]+q[3]+q[5]+q[7])/4};};
 const click=async(n)=>{const p=await center(n);await page.mouse.click(p.x,p.y);};
 const tap=async(re)=>click(await locate(re,'button'));
 const target=async(n,name,min=44)=>{const b=await rect(n);targets.push({name,width:b.width,height:b.height,min,top:Math.min(...[1,3,5,7].map(i=>b.q[i])),bottom:Math.max(...[1,3,5,7].map(i=>b.q[i]))});assert(b.height>=min-.5&&b.width>=min-.5,`${name} target ${b.width}×${b.height} under ${min}`);};
 const handle=async(detent)=>{const n=await until(async()=>{const all=(await nodes(position)).filter(n=>n.role?.value==='button');return all.length===1&&detent.test(all[0].name.value)?all[0]:null;},'single actionable sheet handle in '+detent);await target(n,`handle ${detent}`);return n;};
 const closed=async()=>until(async()=>!(await nodes(/(?:Короткое|Среднее|Полное) положение|^(?:Развернуть|Свернуть) шторку$/)).some(n=>n.role?.value==='button'),'sheet did not physically close');
 const stableButton=async(re,{insideSheet=false}={})=>until(async()=>{const a=(await nodes(re)).filter(n=>n.role?.value==='button');if(a.length!==1)return false;const r1=await rect(a[0]);await sleep(110);const b=(await nodes(re)).filter(n=>n.role?.value==='button');if(b.length!==1)return false;const r2=await rect(b[0]);if(!r1.q.every((v,i)=>Math.abs(v-r2.q[i])<.5))return false;
  const vp=page.viewportSize(),xs=r2.q.filter((_,i)=>i%2===0),ys=r2.q.filter((_,i)=>i%2===1);if(Math.min(...xs)<0||Math.max(...xs)>vp.width||Math.min(...ys)<0||Math.max(...ys)>vp.height)return false;
  if(insideSheet){const hs=(await nodes(/Среднее положение/)).filter(n=>n.role?.value==='button');if(hs.length!==1)return false;const h=await rect(hs[0]),top=Math.min(...h.q.filter((_,i)=>i%2===1));const panelLeft=(vp.width-Math.min(640,vp.width-16))/2,panelRight=vp.width-panelLeft;if(Math.min(...ys)<top||Math.max(...ys)>vp.height-8+.5||Math.min(...xs)<panelLeft-.5||Math.max(...xs)>panelRight+.5)return false;}
  return b[0];},'button did not physically settle in visible target '+re);
 const shot=async(name)=>{await page.mouse.move(1,1);await sleep(100);await page.screenshot({path:path.join(out,`${design}-${theme}-${name}.png`)});};
 const mark=message=>checks.push(message);
 const ledger=()=>network.filter(r=>r.method!=='OPTIONS');
 const sameNoEffects=(from=0)=>{const a=ledger().slice(from);assert(!a.some(writeRequest),'unexpected mutation during partial: '+JSON.stringify(a.filter(writeRequest)));assert(!a.some(mediaRequest),'unexpected media during partial: '+JSON.stringify(a.filter(mediaRequest)));};
 const coords=(f)=>{const vp=page.viewportSize();return {x:vp.width/2+f.dx,y:(vp.height-(design==='classic'?100:0))/2+f.dy};};
 const physical=async(f)=>{const p=coords(f);await page.mouse.click(p.x,p.y);};
 const labelYear=async(f,full=false)=>until(async()=>{const a=await ax();const names=a.filter(n=>['heading','StaticText','banner','group'].includes(n.role?.value)).map(n=>n.name.value);const exact=f.name+' '+f.year;assert(!names.some(n=>n.includes('Со сведениями Без сведений '+exact)),'unrelated map legend merged into building title AX');if(names.includes(exact)||(names.includes(f.name)&&names.includes(f.year)))return true;if(!full)return false;const exactYear=new RegExp('(?:^|\\s)'+escapeRe(f.year)+'(?:$|\\s)');return a.some(n=>n.role?.value==='heading'&&n.name.value===f.name)&&a.some(n=>n.role?.value==='group'&&exactYear.test(n.name.value));},'exact title and year not found '+f.name+' '+f.year);
 const hideLabel=async(re)=>assert.equal((await nodes(re)).length,0,'unexpected AX label '+re);
 const openMap=async(city)=>{currentStep=`map-${city}`;await tap(/^Карта(?: Tab.*)?$/);await until(()=>network.some(r=>r.path==='/v1/map/features'&&new URLSearchParams(r.query).get('city')===city),'missing map geometry GET '+city);await sleep(600);};
 try {
  await page.goto(url);const placeholder=page.locator('flt-semantics-placeholder');await placeholder.waitFor({state:'attached',timeout:15000}).catch(()=>{});if(await placeholder.count()){await placeholder.evaluate(e=>{const r=e.getBoundingClientRect();e.dispatchEvent(new MouseEvent('click',{bubbles:true,composed:true,cancelable:true,clientX:r.left+r.width/2,clientY:r.top+r.height/2}));});await sleep(500);}await page.locator('flt-semantics').first().waitFor({state:'attached',timeout:15000});
  const searchClose=(await nodes(/^Закрыть поиск$/)).find(n=>n.role?.value==='button');if(searchClose){await click(searchClose);await sleep(450);}
  await openMap('spb');const a=feature('spb','a'),b=feature('spb','b'),c=feature('spb','c');
  currentStep='rapid-ten-partial';const beforeRapid=ledger().length;const start=Date.now();
  // Same actual point tap repeated; test debounce rather than CDP DOM event injection.
  for(let i=0;i<10;i++)await physical(a);
  assert(Date.now()-start<1500,'ten physical clicks unexpectedly slow');
  await labelYear(a);await handle(/Среднее/);await sleep(400);
  const rapid=ledger().slice(beforeRapid);assert.equal(rapid.filter(detailRequest).length,1,'one exact feature GET on ten rapid taps');assert.equal(rapid.filter(detailRequest)[0].path,`/v1/feature/${a.id}`);sameNoEffects(beforeRapid);mark('ten physical taps, one exact GET, no media/POST');
  const detailsButton=await locate(/^Подробнее$/,'button');await target(detailsButton,'medium details');const detailsRect=await rect(detailsButton);assert(Math.min(...[1,3,5,7].map(i=>detailsRect.q[i]))>=0&&Math.max(...[1,3,5,7].map(i=>detailsRect.q[i]))<=page.viewportSize().height,'medium Подробнее clipped outside viewport');await target(await locate(/^Нарисовать$/,'button'),'medium draw');await target(await locate(/^Поделиться$/,'button'),'medium share');await target(await locate(/^Маршрут$/,'button'),'medium route');await shot('spb-medium');
  currentStep='cancelled-upward-drag';const dragStart=await center(await handle(/Среднее/));const beforeDrag=ledger().length;
  await page.mouse.move(dragStart.x,dragStart.y);await page.mouse.down();await page.mouse.move(dragStart.x,Math.max(30,dragStart.y-180),{steps:6});await page.mouse.move(dragStart.x,dragStart.y,{steps:10});await sleep(150);await page.mouse.up();await sleep(750);await handle(/Среднее/);sameNoEffects(beforeDrag);mark('cancelled upward drag never admitted entry/media');
  currentStep='compact';// physical downward drag on the handle, not dismissal; compact target is ~120px lower than medium.
  const h=await center(await handle(/Среднее/));await page.mouse.move(h.x,h.y);await page.mouse.down();await page.mouse.move(h.x,Math.min(690,h.y+300),{steps:20});await sleep(160);await page.mouse.up();await sleep(800);await handle(/Короткое/);await labelYear(a);await hideLabel(/^Подробнее$/);await hideLabel(/^Нарисовать$/);sameNoEffects(beforeRapid);await shot('spb-compact');{const v=page.viewportSize(),g=await rect(await handle(/Короткое/)),y=Math.max(0,Math.floor(Math.min(...g.q.filter((_,i)=>i%2===1))-8));await page.screenshot({path:path.join(out,`${design}-${theme}-spb-compact-grip.png`),clip:{x:Math.floor(v.width/2-100),y,width:200,height:Math.min(90,v.height-y)}});}
  await click(await handle(/Короткое/));await sleep(650);await handle(/Среднее/);
  currentStep='stale-feature';slowId=b.id;slowGate=new Promise(r=>releaseSlow=r);const beforeStale=ledger().length;await physical(b);await until(()=>ledger().some(r=>r.path===`/v1/feature/${b.id}`),'delayed old feature GET not dispatched');await physical(c);await labelYear(c);releaseSlow();slowGate=null;slowId=null;await sleep(400);await labelYear(c);await hideLabel(new RegExp('(?:^|\\s)'+escapeRe(b.year)+'(?:$|\\s)'));sameNoEffects(beforeStale);mark('stale delayed response discarded after exact selection change');
  currentStep='spb-photo-full';await physical(a);await labelYear(a);await handle(/Среднее/);sameNoEffects(beforeRapid);permittedEntry=`/v1/building-research/${a.identity}/entry`;
  await tap(/^Подробнее$/);await handle(/Полное/);await until(()=>ledger().some(r=>r.path===`/v1/photo/${a.media}`),'photo fetched only after full');await until(()=>entered.has(`/v1/building-research/${a.identity}/entry`),'missing mock settled entry');await sleep(800);await labelYear(a,true);
  // Actual AX controls must each be one full-size actionable target, not
  // duplicate semantics layered over the same visual media selector.
  for(const item of [/^Фото$/,/^Нарисовать$/]){
   const matches=(await nodes(item)).filter(n=>n.role?.value==='button');if(matches.length!==1)visualIssues.push('expected one full media selector AX item '+item+', got '+matches.length);else try{await target(matches[0],'full media selector '+item);}catch(e){visualIssues.push(String(e));}
  }
  if((await ax()).some(n=>/(?:^|\s)Проверено(?:$|\s)/.test(n.name.value)))visualIssues.push('ordinary verified badge visible inline in full sheet');
  const footer=[];for(const item of [/^Надёжность сведений:/,/^Дополнить карточку$/]){
   const matches=(await nodes(item)).filter(n=>n.role?.value==='button');
   if(matches.length===1){
    const b=await rect(matches[0]);const top=Math.min(...[1,3,5,7].map(i=>b.q[i])),bottom=Math.max(...[1,3,5,7].map(i=>b.q[i]));try{await target(matches[0],'full footer '+item);}catch(e){visualIssues.push(String(e));}
    footer.push({item:String(item),top,bottom,fullyVisible:top>=0&&bottom<=page.viewportSize().height});
   }else footer.push({item:String(item),fullyVisible:false,actionableCount:matches.length});
  }
  mark('full footer geometry at 393×852 '+JSON.stringify(footer));
  if(!footer[0].fullyVisible)visualIssues.push('reliability footer missing or clipped at 393×852 with four known facts');
  await shot('spb-full-photo');assert.equal((await nodes(position)).filter(n=>n.role?.value==='button').length,1);mark('photo and one mock /entry only after settled full');const aTerminalStart=ledger().length;
  currentStep='full-reliability-internal';const reliabilityStart=ledger().length;
  await tap(/^Надёжность сведений:/);await locate(/^Надёжность сведений(?:$|\s)/,'heading');await locate(/Проверено/);await locate(/1902–1904/);await handle(/Полное/);
  const backName=/^Назад · Дом Зингера$/;const back=await stableButton(backName);assert.equal((await nodes(backName)).filter(n=>n.role?.value==='button').length,1);await target(back,'internal reliability Back');await shot('full-reliability');
  await click(back);await labelYear(a,true);await locate(/^Надёжность сведений:/,'button');await handle(/Полное/);await sleep(400);sameNoEffects(reliabilityStart);assert(!ledger().slice(reliabilityStart).some(r=>r.path==='/v1/house/nearby'),'internal evidence step triggered nearby request');mark('reliability internal step, verified fields, one 44pt Back, exact root restored without mutation/media/nearby');
  currentStep='full-landscape';await page.setViewportSize({width:900,height:460});await sleep(600);await handle(/Полное/);await shot('landscape-full');
  const rootAction=await locate(/^Открыть целиком$/,'button');const rootRect=await rect(rootAction);let measuredWidth=rootRect.width>=320?rootRect.width:null;
  if(measuredWidth===null){const sn=(await nodes(/^Поделиться$/)).find(n=>n.role?.value==='button'),rn=(await nodes(/^Маршрут$/)).find(n=>n.role?.value==='button');if(sn&&rn){const share=await rect(sn),route=await rect(rn);const left=Math.min(...share.q.filter((_,i)=>i%2===0),...route.q.filter((_,i)=>i%2===0)),right=Math.max(...share.q.filter((_,i)=>i%2===0),...route.q.filter((_,i)=>i%2===0));measuredWidth=right-left+32;}}
  if(measuredWidth===null||measuredWidth>640.5)visualIssues.push('landscape full width not proven≤640: '+measuredWidth);mark('900×460 full media/action panel width '+measuredWidth);
  await click(await handle(/Полное/));await sleep(650);await handle(/Короткое/);await labelYear(a);await shot('landscape-compact');await click(await handle(/Короткое/));await handle(/Полное/);await locate(/^Открыть целиком$/,'button');await sleep(400);await hideLabel(/^Подробнее$/);assert.equal(ledger().filter(r=>r.path===`/v1/building-research/${a.identity}/entry`&&r.method==='POST').length,1);mark('900×460 no medium detent, compact→full, no repeated entry');
  await page.setViewportSize({width:393,height:852});await sleep(600);await handle(/Полное/);await labelYear(a,true);
  currentStep='full-cycle';
  // Cycle full→compact→medium→full, same selection: no second POST.
  await click(await handle(/Полное/));await sleep(650);await handle(/Короткое/);await click(await handle(/Короткое/));await sleep(650);await handle(/Среднее/);await tap(/^Подробнее$/);await handle(/Полное/);await sleep(500);assert.equal(ledger().filter(r=>r.path===`/v1/building-research/${a.identity}/entry`&&r.method==='POST').length,1);sameNoEffects(aTerminalStart);assert(!ledger().slice(aTerminalStart).some(r=>r.path==='/v1/house/nearby'),'unchanged terminal A reentry triggered nearby request');mark('unchanged terminal A retained across full landscape/cycles: no new media/nearby/POST');
  await page.keyboard.press('Escape');await closed();await locate(/Нажмите на выделенный контур здания или отметку/);
  currentStep='spb-no-photo-full';await physical(c);await labelYear(c);await handle(/Среднее/);permittedEntry=`/v1/building-research/${c.identity}/entry`;await click(await stableButton(/^Подробнее$/,{insideSheet:true}));await handle(/Полное/);await until(()=>entered.has(`/v1/building-research/${c.identity}/entry`),'missing second exact mock settled entry');await locate(/Фото пока нет/);await locate(/^Нарисовать$/,'button');await shot('spb-full-no-photo');
  currentStep='draw-chooser';const writesBefore=ledger().filter(writeRequest).length;await tap(/^Нарисовать$/);await locate(/Как нарисовать\?/);await locate(/Рисунок начнётся сразу/);assert.equal(ledger().filter(writeRequest).length,writesBefore,'opening chooser must not start drawing');await shot('draw-chooser');
  // Explicit-kind selection is the only permitted illustration mutation.
  currentStep='draw-explicit';permittedDraw=`/v1/illustration/${c.media}`;await click(await locate(/^ИИ(?:\s+Находит фотографии здания и рисует по ним)?$/,'button'));await until(()=>draws.has(`/v1/illustration/${c.media}`),'missing mock explicit kind POST');await locate(/Изучаю детали и выбираю ракурс/);await sleep(250);if((await nodes(/^(?:ИИ|ИИ Бета|Нарисовать)$/)).some(n=>n.role?.value==='button'))visualIssues.push('running cat stage obscured by active media selector');await shot('draw-running');assert.equal(ledger().filter(illustrationWrite).length,1);mark('chooser read-only; exactly one explicit mock draw POST');
  currentStep='draw-ready';readyDrawing=true;await until(()=>ledger().some(r=>r.method==='GET'&&r.path===`/v1/illustration/${c.media}`&&r.step==='draw-ready'),'no ready poll',20000);await locate(/Создано ИИ · примерный вид/);await locate(/^ИИ Бета$/,'button');await shot('draw-ready');
  await page.keyboard.press('Escape');await closed();
  currentStep='msk-city';await tap(/^Санкт-Петербург$/);await handle(/Среднее/);await click(await stableButton(/^Москва$/));await closed();await until(()=>network.some(r=>r.path==='/v1/map/features'&&new URLSearchParams(r.query).get('city')==='msk'),'Moscow geometry missing');await sleep(850);
  const m=feature('msk','a');const mStart=ledger().length;await physical(m);await labelYear(m);await handle(/Среднее/);sameNoEffects(mStart);await shot('moscow-medium');
  currentStep='map-pan';const mapReads=()=>network.filter(r=>r.path==='/v1/map/features').length;const panBefore=mapReads();await page.mouse.move(194,235);await page.mouse.down();await page.mouse.move(248,267,{steps:12});await page.mouse.up();await until(()=>mapReads()>panBefore,'map pan did not reach real geometry read');await handle(/Среднее/);await shot('moscow-panned');
  currentStep='responsive';
  // Preserve the active selection while resizing; no conditional skip.
  await page.setViewportSize({width:320,height:852});await sleep(550);await handle(/Среднее/);await labelYear(m);await shot('narrow-medium');{const d=(await nodes(/^Подробнее$/)).filter(n=>n.role?.value==='button');if(d.length!==1)visualIssues.push('320px Подробнее missing');else{const b=await rect(d[0]);if(b.height<43.5||Math.max(...[1,3,5,7].map(i=>b.q[i]))>page.viewportSize().height)visualIssues.push('320px Подробнее clipped or under44');}}sameNoEffects(mStart);mark('320px responsive active sheet');
  await page.setViewportSize({width:900,height:844});await sleep(600);await handle(/Среднее/);await labelYear(m);await shot('wide-medium');sameNoEffects(mStart);mark('900px responsive active sheet');
  await page.setViewportSize({width:393,height:852});await sleep(550);
  // Blank map coordinate safely left of the central pins and away from zoom/status.
  await page.mouse.click(30,235);await closed();sameNoEffects(mStart);mark('Moscow exact selection, actual map pan, blank map dismiss, no writes/media');
  assert.equal(unauthorized.length,0,JSON.stringify(unauthorized));assert.equal(errors.length,0,JSON.stringify(errors));assert.equal(ledger().filter(entryRequest).length,2,'one per exact full fixture');assert.equal(ledger().filter(illustrationWrite).length,1);assert.equal(visualIssues.length,0,JSON.stringify(visualIssues));report.push({design,theme,pass:true,checks,visualIssues,network:ledger(),targets,errors,unauthorized});
 }catch(err){if(releaseSlow)releaseSlow();await shot('failure').catch(()=>{});report.push({design,theme,pass:false,step:currentStep,error:String(err),checks,visualIssues,network:ledger(),targets,errors,unauthorized,ax:(await ax().catch(()=>[])).map(n=>({name:n.name?.value,role:n.role?.value}))});}
 }finally{await context.close();}
 }}finally{await browser.close();server.close();fs.writeFileSync(path.join(out,'report.json'),JSON.stringify({fixture:'synthetic exact feature map / local mock media / intercepted writes only',results:report},null,2));console.log(JSON.stringify(report.map(r=>({design:r.design,theme:r.theme,pass:r.pass,step:r.step,error:r.error,checks:r.checks,visualIssues:r.visualIssues,unauthorized:r.unauthorized})),null,2));}
 assert(report.length===4&&report.every(r=>r.pass),'building sheet Chromium checks failed; see report.json');
})().catch(error=>{console.error(error);process.exitCode=1;});
