// Real built Flutter UI. Synthetic local/API fixtures; no production traffic.
const fs=require('fs'),path=require('path'),http=require('http'),crypto=require('crypto'),assert=require('node:assert/strict');
const {chromium}=require('playwright');
// An optional share of the cases, as 0/3, so that they can run side by side.
const [part,parts]=(process.argv[4]||'0/1').split('/').map(Number);
const root=path.resolve(process.argv[2]||'build/web'),out=path.resolve(process.argv[3]||'public-read-browser');
fs.mkdirSync(out,{recursive:true});
const tile=fs.readFileSync(path.join(__dirname,'city-sheet-fixture-map.png'));
const types={'.html':'text/html','.js':'text/javascript','.json':'application/json','.wasm':'application/wasm','.png':'image/png','.svg':'image/svg','.ttf':'font/ttf','.woff2':'font/woff2'};
const host='public-read-fixture.invalid';
const cors={'access-control-allow-origin':'*','access-control-allow-headers':'*','access-control-allow-methods':'GET,HEAD,POST,OPTIONS'};
const wait=ms=>new Promise(r=>setTimeout(r,ms));
const hash=s=>crypto.createHash('sha256').update(s).digest('hex').slice(0,16);
const city={id:'spb',name:'Санкт-Петербург',lat:59.9343,lon:30.3351,zoom:16,footprints:true,bounds:[29.4,59.55,31,60.25],building_count:120};
const msk={...city,id:'msk',name:'Москва',lat:55.7517,lon:37.6178,bounds:[37,55.3,38,56]};
const catalog={cities:[city,msk]},id='msk-osm-way-123456',media='msk-'+hash('msk/'+id);
const fact=value=>({value,confidence:'verified',sources:[{value,confidence:'verified',source:{title:'Локальный тест',url:'https://example.org/source'}}]});
const publicHouse=(known=true,owner=false)=>({city_id:'msk',feature_id:id,r_name:owner?'Дом только для владельца':'Опубликованный дом',r_adress:'Тестовая улица, 1',lat:msk.lat,lon:msk.lon,
 ...(known?{r_years_string:'1902',r_style:'Модерн',r_architect:'Тестовый архитектор',
 building_facts:{name:fact(owner?'Дом только для владельца':'Опубликованный дом'),address:fact('Тестовая улица, 1'),years:fact('1902'),style:fact('Модерн'),architect:fact('Тестовый архитектор')},
 photo:{url:'/v1/photo/'+media,author:'Локальная схема',license:'CC0',page:'https://commons.wikimedia.org/wiki/File:Fixture.png'}}:{})});
const precisionFacts={
 name:fact('Опубликованный дом'),address:fact('Тестовая улица, 1'),
 years:{value:'1877',confidence:'source_reported',sources:[{value:'1877',confidence:'source_reported',source:{title:'Архивный источник года',url:'https://example.org/year'}}]},
 style:{value:'Проверенный стиль',confidence:'verified',sources:[{value:'Проверенный стиль',confidence:'verified',verified:true,source:{title:'Проверенный архив стиля',url:'https://example.org/style'}}]},
 purpose:{value:'Назначение из ИИ',confidence:'ai_found',sources:[{value:'Назначение из ИИ',confidence:'ai_found',source:{title:'Источник назначения ИИ',url:'https://example.org/purpose'}}]},
 floors:{value:'5',confidence:'source_reported',sources:[{value:'5',confidence:'source_reported',source:{title:'Реестр этажей',url:'https://example.org/floors'}}]},
};
const strictFacts={...precisionFacts,...Object.fromEntries(['years','purpose','floors'].map(k=>[k,{confidence:'unknown',sources:[]}]))};
const precisionHouse=()=>({...publicHouse(),r_years_string:'1877',r_style:'Проверенный стиль',r_architect:'',building_facts:precisionFacts});
const feature={type:'Feature',id,properties:{name:'Опубликованный дом',address:'Тестовая улица, 1',source:'OpenStreetMap',has_meaningful_info:true},
 geometry:{type:'Polygon',coordinates:[[[msk.lon-.0005,msk.lat-.0005],[msk.lon+.0005,msk.lat-.0005],[msk.lon+.0005,msk.lat+.0005],[msk.lon-.0005,msk.lat+.0005],[msk.lon-.0005,msk.lat-.0005]]]}};
(async()=>{
 const server=http.createServer((req,res)=>{
  const p=decodeURIComponent(new URL(req.url,'http://x').pathname),file=path.resolve(root,'.'+(p==='/'?'/index.html':p));
  if(!file.startsWith(root+path.sep)||!fs.existsSync(file)||!fs.statSync(file).isFile())return res.writeHead(404).end();
  res.writeHead(200,{'content-type':types[path.extname(file)]||'application/octet-stream'});fs.createReadStream(file).pipe(res);
 });
 await new Promise(r=>server.listen(0,'127.0.0.1',r));
 const origin='http://127.0.0.1:'+server.address().port;
 const browser=await chromium.launch({executablePath:process.env.CHROME,headless:true,args:['--no-sandbox','--use-angle=swiftshader','--enable-unsafe-swiftshader','--disable-dev-shm-usage']});
 const report=[];
 async function run({name,design='glass',theme='light',width=393,mode='guest',known=true,spb=false,transition=false,map=false,precision=false,mapSheet=false}){
  const height=852,ctx=await browser.newContext({viewport:{width,height},deviceScaleFactor:1,locale:'ru-RU',reducedMotion:'reduce',serviceWorkers:'block'});
  const ledger=[],bad=[],errors=[],checks=[];let phase='boot';
  // A guest has signed in with Yandex too; without a session nothing opens.
  const session=mode==='owner'?'fixture-owner':mode==='private'?null:'fixture-guest';
  await ctx.addInitScript(({design,theme,session,spb,catalog,precision})=>{
   const prefs={'appearance.design':design,'appearance.themeMode':theme,'appearance.animations':false,
    'appearance.mapStyle':'osm','onboarding.seen':true,'release.seenVersion':'99.99.99',
    'location.city':spb?'spb':'msk','location.cities':JSON.stringify(catalog),
    ...(precision?{'location.research_accuracy':'expanded'}:{})};
   if(session){prefs['account.session']=session;prefs['account.provider']='yandex'}
   for(const [key,value] of Object.entries(prefs))if(session||!key.startsWith('account.')){
    if(localStorage.getItem('flutter.'+key)===null && !session || session && !sessionStorage.getItem('fixture-role-seeded'))
      localStorage.setItem('flutter.'+key,JSON.stringify(value));
   }
   sessionStorage.setItem('fixture-role-seeded','1');
  },{design,theme,session,spb,catalog,precision});
  const permittedGuest=p=>/^\/v1\/(?:cities|city\/houses|map\/features|osm\/search|feature\/[^/]+(?:\/osm)?|building-research\/[^/]+|house(?:\/id\/[^/]+|\/nearby)?|architect(?:\/biography)?|suggest|purpose\/[^/]+|photo\/[^/]+|illustration\/[^/]+(?:\/beta|\/approximate)?)$/.test(p);
  await ctx.route('**/*',async route=>{
   const req=route.request(),u=new URL(req.url()),method=req.method(),auth=req.headers().authorization||'';
   if(u.origin===origin)return route.continue();
   if(method==='OPTIONS')return route.fulfill({status:204,headers:cors});
   if(['www.gstatic.com','fonts.gstatic.com','fonts.googleapis.com'].includes(u.hostname)&&['GET','HEAD'].includes(method)&&!auth)return route.continue();
   if(u.hostname==='tile.openstreetmap.org'&&!auth)return route.fulfill({body:tile,contentType:'image/png',headers:cors});
   if(u.hostname!==host){bad.push('unexpected origin '+method+' '+u.hostname+u.pathname);return route.abort();}
   const p=u.pathname,owner=auth==='Bearer fixture-owner',guest=auth==='Bearer fixture-guest';
   ledger.push({phase,method,path:p,query:u.search,role:owner?'owner':guest?'guest':auth?'unknown':'anonymous'});
   const json=(data,status=200)=>route.fulfill({json:data,status,headers:cors});
   if(p==='/v1/auth')return mode==='failed'?json({},503):json({providers:['yandex'],...(mode==='refused'?{}:{guest_read_only:true})});
   if(p==='/v1/auth/owner')return owner?json({owner:true}):json({},403);
   if(p==='/v1/version'||p==='/test')return json({version:'0.42.0'});
   if(p==='/v1/auth/start'&&transition&&method==='GET'&&!auth)return route.fulfill({status:302,headers:{...cors,location:origin+'/?signin=fixture-ticket'}});
   if(p==='/v1/auth/session'&&transition&&method==='POST'&&!auth){
     const body=req.postDataJSON();if(body?.ticket!=='fixture-ticket'||!body?.verifier)bad.push('invalid explicit ticket');
     return json({session:'fixture-guest'});
   }
   if(method!=='GET'&&method!=='HEAD'){bad.push('forbidden mutation '+method+' '+p);return json({},403);}
   if(!owner&&(!permittedGuest(p)||!guest)){bad.push('forbidden guest read '+p+' '+auth);return json({},403);}
   if(p==='/v1/cities')return json(precision&&owner?{cities:catalog.cities.map(c=>({...c,building_research_enabled:true}))}:catalog);
   if(p==='/v1/city/houses'){
     if(u.searchParams.get('city')==='spb'){
       return json({},400);
     }
     return json({houses:[precision?precisionHouse():publicHouse(true,owner)],total:1});
   }
   if(p==='/v1/map/features')return json({type:'FeatureCollection',truncated:false,features:[feature]});
   if(p==='/v1/feature/'+id)return json({city:'msk',id,status:known?'known':'metadata_only',name:'Опубликованный дом',address:'Тестовая улица, 1',
     photo_status:known?'ready':'not_published',house:precision?precisionHouse():publicHouse(known,owner),lat:msk.lat,lon:msk.lon});
   if(p==='/v1/building-research/'+id)return json({city:'msk',id,status:known?'partial':'not_tried',
      reason:owner?'':'guest_read_only',search_available:false,free_search_available:false,entry_available:false,
      building_facts:precision?(u.searchParams.get('accuracy')==='strict'?strictFacts:precisionFacts):known?publicHouse().building_facts:{},missing_fields:known?['purpose']:['years','style','architect','purpose'],filtered_fields:precision&&u.searchParams.get('accuracy')==='strict'?['years','purpose','floors']:[]});
   if(p==='/v1/photo/'+media)return known?route.fulfill({body:tile,contentType:'image/png',headers:cors}):json({},404);
   if(p==='/v1/house/nearby'||p==='/v1/architect'||p==='/v1/suggest')return json([]);
   return json({},404);
  });
  const page=await ctx.newPage();page.on('pageerror',e=>errors.push(e.message));
  const cdp=await ctx.newCDPSession(page);await cdp.send('Accessibility.enable');
  const ax=async()=>(await cdp.send('Accessibility.getFullAXTree')).nodes.filter(n=>!n.ignored&&n.name?.value);
  const names=async()=>(await ax()).map(n=>n.name.value);
  async function enable(){
   const p=page.locator('flt-semantics-placeholder');await p.waitFor({state:'attached',timeout:15000}).catch(()=>{});
   if(await p.count())await p.evaluate(e=>{let r=e.getBoundingClientRect();e.dispatchEvent(new MouseEvent('click',{bubbles:true,composed:true,cancelable:true,clientX:r.left+r.width/2,clientY:r.top+r.height/2}));});
   await wait(500);
  }
  async function get(re,role){for(let i=0;i<55;i++){const hits=(await ax()).filter(n=>re.test(n.name.value)&&(!role||n.role?.value===role));const n=hits.find(n=>['button','tab','switch','checkbox'].includes(n.role?.value))||hits[0];if(n)return n;await wait(200)}throw Error('missing '+re+' '+JSON.stringify(await names()));}
  async function click(re,role){
   for(let tries=0;tries<7;tries++){
    const n=await get(re,role);let q;
    try{q=(await cdp.send('DOM.getBoxModel',{backendNodeId:n.backendDOMNodeId})).model.border;}catch(_){}
    if(q){const x=(q[0]+q[4])/2,y=(q[1]+q[5])/2;if(x>=0&&x<=width&&y>=0&&y<height-20){await page.mouse.click(x,y);return;}}
    await page.mouse.move(width*.6,height*.65);await page.mouse.wheel(0,450);await wait(300);
   }
   throw Error('not reachable '+re);
  }
  async function closeSearch(){
   const buttons=(await ax()).filter(n=>n.name.value==='Закрыть поиск'&&n.role?.value==='button');
   if(buttons.length){await click(/^Закрыть поиск$/,'button');await wait(350);}
  }
  const shot=async(label)=>{await page.mouse.move(1,1);await wait(250);await page.screenshot({path:path.join(out,name+'-'+label+'.png')})};
  async function guestActions(){
   const list=await names();
   assert(!list.some(n=>/Найти сведения|Нарисовать|Создать рисунок|Промпт|Ход поиска|Дополнить карточку|Проверить состояние|Найти назначение|Мои рисунки|Сбросить рисунки|Расходы на ИИ/i.test(n)),JSON.stringify(list));
  }
  try{
   const direct=!precision&&!spb&&!transition&&!map&&!['private','refused','failed'].includes(mode);
   await page.goto(origin+(direct?'/?city=msk&building='+id:'/'));await enable();if(!direct&&design==='classic')await closeSearch();
   if(['private','refused','failed'].includes(mode)){
    await get(/открыта только владельцу|Не удалось подтвердить|Войти через Яндекс/);
    assert(!ledger.some(x=>permittedGuest(x.path)),'private gate opened');checks.push('closed without a confirmed session');await shot('private');
   }else if(precision){
    // Same exact stored payload and real precision controls in both roles.
    // No source link is navigated and no automatic entry is allowed.
    await get(/Опубликованный дом/);await get(/1877/);
    async function selectMode(label,value){
      await click(/^Москва$/);await wait(550);await click(new RegExp('^'+label+'$'));await wait(450);
      assert.equal(await page.evaluate(()=>JSON.parse(localStorage.getItem('flutter.location.research_accuracy'))),value);
      await page.keyboard.press('Escape');await wait(350);
    }
    async function exactCard(){await page.goto(origin+'/?city=msk&building='+id);await enable();await get(/Опубликованный дом/);await get(/Проверенный стиль/);}
    phase='strict';await selectMode('Строгая','strict');
    assert(!(await names()).some(n=>/1877/.test(n)),'strict discovery displays raw reported year');
    await exactCard();await get(/Надёжность сведений/);
    assert(!(await names()).some(n=>/1877|Назначение из ИИ/.test(n)),'strict card displays raw expanded facts');
    await shot('strict-card');await click(/Надёжность сведений:.*Поля и источники/);await get(/Точность сведений: Строгая/);
    assert(!(await names()).some(n=>/Архивный источник года|Источник назначения ИИ|Реестр этажей/.test(n)),'strict source leakage');
    await shot('strict-cat');checks.push('strict exact stored card and local sources');
    phase='expanded';await page.goto(origin+'/');await enable();if(design==='classic')await closeSearch();
    await get(/Опубликованный дом/);await selectMode('Расширенная','expanded');
    await get(/1877/);await exactCard();await get(/1877/);
    await shot('expanded-card');await click(/Надёжность сведений:.*Поля и источники/);await get(/Точность сведений: Расширенная/);
    await get(/Архивный источник года/);await shot('expanded-cat');
    assert(ledger.some(x=>x.path==='/v1/building-research/'+id&&x.query.includes('accuracy=strict')),'strict stored read missing');
    assert(ledger.some(x=>x.path==='/v1/building-research/'+id&&x.query.includes('accuracy=expanded')),'expanded stored read missing');
    checks.push('expanded source parity, no provider work');
   }else if(transition){
    await get(/Дом только для владельца/);await shot('owner-home');checks.push('owner verified');
    phase='signout';await click(/^Настройки(?: Tab 3 of 3)?$/);await wait(400);if(design==='glass'){await click(/Личный аккаунт/,'button');await wait(700);}await click(/Выйти/);await wait(650);await get(/Войти через Яндекс/);assert(!(await names()).some(n=>/Дом только для владельца/.test(n)),'owner row retained');
    assert.equal(await page.evaluate(()=>localStorage.getItem('flutter.location.cities')),null);
    await shot('signed-out');checks.push('signed out: nothing is left');
    phase='explicit-signin';await click(/Войти через Яндекс/,'button');await page.waitForURL(origin+'/',{timeout:20000}).catch(()=>{});await enable();if(design==='classic')await closeSearch();
    await get(/Опубликованный дом/);await guestActions();
    assert(!(await names()).some(n=>/Дом только для владельца/.test(n)),'owner row in the guest scope');await shot('guest-home');
    phase='guest-settings';await click(/^Настройки(?: Tab 3 of 3)?$/);await wait(300);await get(design==='glass'?/Личный аккаунт/:/Выйти/);await guestActions();
    if(design==='glass'){await shot('guest-settings-root');await click(/Точность сведений/,'button');await wait(700);await get(/Строгая/);await guestActions();}
   await shot('guest-settings');
    checks.push('owner→signed out→guest');
   }else if(map){
    await get(/Опубликованный дом/);await click(/^Карта(?: Tab 2 of 3)?$/);await get(/^Фильтры$/);
    for(let i=0;i<50&&!ledger.some(x=>x.path==='/v1/map/features');i++)await wait(100);
    // The squares around the screen are loaded ahead; wait until they settle.
    for(let last=-1,now=0;last!==now;){last=now;await wait(1200);now=ledger.filter(x=>x.path==='/v1/map/features').length;}
    const count=ledger.filter(x=>x.path==='/v1/map/features').length;
    assert(count>0,'initial accepted map request missing');
    await click(/^Со сведениями, не выбрано$/,'button');await get(/^Со сведениями, выбрано$/,'button');
    assert.equal(ledger.filter(x=>x.path==='/v1/map/features').length,count);
    await guestActions();await shot('guest-map-filter');checks.push('guest map filters local');
    if(mapSheet){
      phase='map-medium';
      // Exact physical contour at the center of the synthetic viewport.
      await page.mouse.click(width/2,(height-(design==='classic'?100:0))/2);
      await get(/Опубликованный дом/);await get(/1902/);
      await get(/^Закрыть$/,'button');await get(/^Подробнее$/,'button');
      assert(!(await names()).some(n=>/^Маршрут$/.test(n)),'route in map sheet');
      await guestActions();await shot('medium');
      phase='map-full';await click(/^Подробнее$/,'button');
      await get(/Назад к карте/,'button');await get(/Надёжность сведений/);
      await guestActions();await shot('full');
      assert(!(await names()).some(n=>/^Маршрут$/.test(n)),'route in full map sheet');
      phase='map-back';await click(/Назад к карте/,'button');await get(/^Закрыть$/,'button');
      await shot('back-medium');await click(/^Закрыть$/,'button');await wait(500);
      assert(!(await names()).includes('Подробнее'),'map card did not close');
      assert(ledger.some(x=>x.path==='/v1/feature/'+id&&x.role==='guest'),'exact guest stored map card missing');
      assert(ledger.some(x=>x.path==='/v1/photo/'+media&&x.role==='guest'),'photo missing');
      checks.push('new map medium→full→back→close, no guest action');
    }
   }else if(spb){
    await get(/Исаакиевский собор/);await guestActions();await shot('spb-home');
    checks.push('the same Petersburg home as the owner');
   }else{
    await get(/Опубликованный дом/);
    if(known)await get(/1902/);else await get(/Фото пока нет|Рисунка пока нет/);
    await guestActions();await shot(known?'known-card':'empty-card');
    assert(ledger.some(x=>x.path==='/v1/feature/'+id&&x.role==='guest'),'exact public card not loaded');
    checks.push('exact shared card, no owner actions');
   }
   assert.equal(bad.length,0,JSON.stringify(bad));assert.equal(errors.length,0,JSON.stringify(errors));
   if(!transition)assert.equal(ledger.filter(x=>x.method==='POST').length,0);
   if(transition)assert.deepEqual(ledger.filter(x=>x.method==='POST').map(x=>x.path),['/v1/auth/session']);
   report.push({name,pass:true,checks,ledger,bad,errors});
  }catch(e){await shot('failure').catch(()=>{});report.push({name,pass:false,error:String(e),phase,checks,ledger,bad,errors,ax:await names().catch(()=>[])});}
  finally{await ctx.close();}
 }
 try{
  for(const c of [
   {name:'private-absent',mode:'private'},
   {name:'refused-without-guest-mode',mode:'refused'},
   {name:'private-failed',mode:'failed',design:'classic',theme:'dark'},
   {name:'guest-glass-light-known',known:true},
   {name:'guest-classic-dark-empty-320',design:'classic',theme:'dark',width:320,known:false},
   {name:'spb-guest-glass',spb:true},
   {name:'spb-guest-classic-320',spb:true,design:'classic',width:320},
   {name:'guest-map-glass',map:true},
   {name:'guest-map-classic-320',map:true,design:'classic',width:320,theme:'dark'},
   {name:'guest-map-sheet-glass',map:true,mapSheet:true},
   {name:'guest-map-sheet-classic-320',map:true,mapSheet:true,design:'classic',width:320,theme:'dark'},
   {name:'precision-guest-glass',precision:true},
   {name:'precision-guest-classic-320',precision:true,design:'classic',theme:'dark',width:320},
   {name:'precision-owner-glass',precision:true,mode:'owner',theme:'dark'},
   {name:'precision-owner-classic',precision:true,mode:'owner',design:'classic'},
   {name:'role-transition-glass',mode:'owner',transition:true},
   {name:'role-transition-classic',mode:'owner',transition:true,design:'classic',theme:'dark',width:320},
  ].filter((_,i)=>i%parts===part))await run(c);
 }finally{await browser.close();server.close();fs.writeFileSync(path.join(out,'report.json'),JSON.stringify(report,null,2));console.log(JSON.stringify(report.map(r=>({name:r.name,pass:r.pass,phase:r.phase,error:r.error,checks:r.checks,bad:r.bad,errors:r.errors})),null,2));}
 if(report.some(r=>!r.pass))process.exitCode=1;
})().catch(e=>{console.error(e);process.exitCode=1});
