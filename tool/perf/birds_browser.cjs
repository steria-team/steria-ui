// Playwright on exact compiled Flutter host. Fixtures are synthetic and local.
const fs=require('fs'),path=require('path'),http=require('http'),assert=require('node:assert/strict');
const {chromium}=require('playwright');
const root=path.resolve(process.argv[2]),out=path.resolve(process.argv[3]);
const reduced=process.argv.includes('--smoke');
fs.mkdirSync(out,{recursive:true});
const tile=fs.readFileSync(path.join(__dirname,'city-sheet-fixture-map.png'));
const art=fs.readFileSync(path.join(__dirname,'../../lib/data/release_art/7.31.0.png'));
const types={'.html':'text/html','.js':'text/javascript','.json':'application/json','.wasm':'application/wasm','.png':'image/png','.svg':'image/svg','.ttf':'font/ttf','.woff2':'font/woff2'};
const server=http.createServer((req,res)=>{
 const p=decodeURIComponent(new URL(req.url,'http://x').pathname), file=path.resolve(root,'.'+(p==='/'?'/index.html':p));
 if(!file.startsWith(root+path.sep)||!fs.existsSync(file)||!fs.statSync(file).isFile())return res.writeHead(404).end();
 res.writeHead(200,{'content-type':types[path.extname(file)]||'application/octet-stream'}); fs.createReadStream(file).pipe(res);
});
// Synthetic silent PCM test signal; no external music or actual bird claims.
const samples=8000*19, wave=Buffer.alloc(44+samples*2);
wave.write('RIFF');wave.writeUInt32LE(wave.length-8,4);wave.write('WAVEfmt ',8);
wave.writeUInt32LE(16,16);wave.writeUInt16LE(1,20);wave.writeUInt16LE(1,22);
wave.writeUInt32LE(8000,24);wave.writeUInt32LE(16000,28);wave.writeUInt16LE(2,32);wave.writeUInt16LE(16,34);
wave.write('data',36);wave.writeUInt32LE(samples*2,40);
const cors={'access-control-allow-origin':'*','access-control-allow-headers':'*','access-control-expose-headers':'Content-Range, Accept-Ranges','accept-ranges':'bytes'};
const wait=ms=>new Promise(r=>setTimeout(r,ms));
const center=b=>[(b[0]+b[2])/2,(b[1]+b[3])/2];
const overlaps=(a,b)=>a&&b&&a[0]<b[2]&&a[2]>b[0]&&a[1]<b[3]&&a[3]>b[1];
(async()=>{
 await new Promise(r=>server.listen(0,'127.0.0.1',r));
 const origin='http://127.0.0.1:'+server.address().port;
 const browser=await chromium.launch({executablePath:process.env.CHROME,headless:true,args:['--no-sandbox','--use-angle=swiftshader','--enable-unsafe-swiftshader','--disable-dev-shm-usage']});
 const report=[];
 async function run(design,theme,width,height,scale,dpr=1){
  const name=[design,theme,width,height,scale].join('-'),bad=[],pageErrors=[],media=[];
  const context=await browser.newContext({viewport:{width,height},deviceScaleFactor:dpr,locale:'ru-RU',
    reducedMotion:'reduce',serviceWorkers:'block',geolocation:{latitude:9.512,longitude:100.055,accuracy:8},permissions:['geolocation']});
  // Real audio element evidence, scoped exclusively to synthetic fixture URLs.
  await context.addInitScript(()=>{
    const players=new Set();window.fixtureAudio=players;window.fixtureAudioSeen=new Set();
    // Local fixture-only editable DOM evidence. No app/model state is written.
    const inputEvents=[];window.fixtureInputEvents=inputEvents;
    const ids=new WeakMap();let nextId=1;
    const editorInfo=el=>{
      if(!el)return null;if(!ids.has(el))ids.set(el,nextId++);
      const parents=[];let current=el;
      for(let i=0;i<7&&current;i++,current=current.parentElement)
        parents.push({tag:current.tagName||'',id:current.id||'',role:current.getAttribute?.('role')||''});
      return {identity:ids.get(el),tag:el?.tagName||'',type:el?.type||'',role:el?.getAttribute?.('role')||'',
      connected:el.isConnected,parents,value:typeof el?.value==='string'?el.value:el?.isContentEditable?el.textContent:'',
      start:el?.selectionStart??null,end:el?.selectionEnd??null};
    };
    window.fixtureEditors=()=>{
      const active=[];let scope=document;
      while(scope?.activeElement){const el=scope.activeElement;active.push(editorInfo(el));scope=el.shadowRoot;}
      return {active,events:inputEvents.slice(-40)};
    };
    for(const type of ['focusin','focusout','beforeinput','input','keydown']){
      window.addEventListener(type,e=>{
       const el=e.composedPath().find(n=>n?.tagName==='INPUT'||n?.tagName==='TEXTAREA'||n?.isContentEditable)||e.target;
       inputEvents.push({type,key:e.key||'',data:e.data||'',inputType:e.inputType||'',editor:editorInfo(el),related:editorInfo(e.relatedTarget)});
       if(inputEvents.length>80)inputEvents.shift();
      },true);
    }
    for(const name of ['play','pause','load']){
      const original=HTMLMediaElement.prototype[name];
      HTMLMediaElement.prototype[name]=function(...args){players.add(this);return original.apply(this,args);};
    }
  });
  await context.route('**/*',async route=>{
   const req=route.request(), u=new URL(req.url());
   if(u.origin===origin||['data:','blob:'].includes(u.protocol))return route.continue();
   if(u.hostname==='tile.openstreetmap.org'&&req.method()==='GET')
    return route.fulfill({body:tile,contentType:'image/png',headers:cors});
   if(u.hostname==='media-fixture.invalid'&&['GET','HEAD','OPTIONS'].includes(req.method())){
    if(req.headers().authorization||req.headers().cookie)bad.push('credential sent to fixture media');
    media.push({path:u.pathname,method:req.method(),range:req.headers().range||''});
    if(req.method()==='OPTIONS')return route.fulfill({status:204,headers:cors});
    if(u.pathname==='/photo.png')return route.fulfill({body:art,contentType:'image/png',headers:cors});
    if(u.pathname==='/audio.wav'){
     const match=req.headers().range?.match(/^bytes=(\d+)-(\d*)$/);
     if(match){const first=Number(match[1]),last=match[2]?Math.min(Number(match[2]),wave.length-1):wave.length-1;
      return route.fulfill({status:206,body:wave.subarray(first,last+1),contentType:'audio/wav',headers:{...cors,'content-range':`bytes ${first}-${last}/${wave.length}`}});}
     return route.fulfill({body:wave,contentType:'audio/wav',headers:cors});
    }
   }
   bad.push(req.method()+' '+u.origin+u.pathname);return route.abort();
  });
  const page=await context.newPage();page.on('pageerror',e=>pageErrors.push(e.message));
  const sample=()=>page.evaluate(()=>JSON.parse(window.birdsReport||'null'));
  const settle=async(predicate,label)=>{for(let i=0;i<100;i++){const r=await sample();if(r&&predicate(r))return r;await wait(120);}throw Error(label+' did not settle '+JSON.stringify(await sample()));};
  const inside=b=>b&&b[0]>=-.5&&b[1]>=-.5&&b[2]<=width+.5&&b[3]<=height+.5;
  const get=async k=>{let r=await settle(s=>inside(s.boxes[k]),k);return r.boxes[k]};
  const clippedIn=(rect,clip)=>inside(rect)&&clip&&rect[0]>=clip[0]-.5&&rect[1]>=clip[1]-.5&&rect[2]<=clip[2]+.5&&rect[3]<=clip[3]+.5;
  const getRow=async(k,listKey)=>{
   for(let i=0;i<25;i++){
    const r=await sample(),clip=r?.boxes[listKey],row=r?.boxes[k];
    if(clippedIn(row,clip))return row;
    if(!clip){await wait(140);continue;}
    const y=Math.min(height-8,Math.max(8,(clip[1]+clip[3])/2));
    await page.mouse.move((clip[0]+clip[2])/2,y);
    const delta=row&&row[1]<clip[1]? -Math.max(100,clip[1]-row[1]+30) : 120;
    await page.mouse.wheel(0,delta);await wait(260);
   }
   throw Error(k+' not accessible within actual '+listKey+' '+JSON.stringify((await sample())?.boxes));
  };
  const click=async(k,listKey)=>{const b=listKey?await getRow(k,listKey):await get(k);await page.mouse.click(...center(b));await wait(250);return b};
  const query=async(value,target='bird-species-king',incremental=false,replace=false)=>{
   // Use the real clear affordance (the mobile editing path), wait for the
   // panel/input to settle, and send an atomic composition, like an IME paste.
   // The reference run additionally types at a human rate to catch dropped
   // key events. No direct controller/model/fixture state writes.
   if((await sample()).state.panel!=='search')await click('bird-search-input');
   await settle(s=>s.state.panel==='search'&&s.state.panelSettled,'settled search panel');
   const clearing=Boolean((await sample()).state.searchText);
   if(clearing&&!replace){
    await click('bird-clear');
    await settle(s=>s.state.searchText===''&&s.state.query===''&&!s.state.searchFocused,'actual clear ends Web editing session');
   }
   if(value){
    if(!replace)await click('bird-search-input');
    await settle(s=>s.state.searchFocused,'search focus');
    await page.waitForFunction(()=>['INPUT','TEXTAREA'].includes(window.fixtureEditors().active.at(-1)?.tag),null,{timeout:4000});
    if(replace)await page.keyboard.press('ControlOrMeta+a');
    await wait(400);
    const attempt={value,incremental,before:await page.evaluate(()=>window.fixtureEditors())};
    if(incremental)await page.keyboard.type(value,{delay:130});
    else await page.keyboard.insertText(value);
    await wait(500);
    attempt.after=await page.evaluate(()=>window.fixtureEditors());
    attempt.model=(await sample()).state.searchText;reportRow.inputAttempts.push(attempt);
    if(attempt.model!==value&&!incremental&&!clearing){
     // Re-focus the visible field, not an unrelated semantic editor.
     await click('bird-search-input');await wait(250);
     const editor=page.locator('input:focus,textarea:focus,[contenteditable="true"]:focus');
     if(await editor.count()===1){await editor.fill(value);await wait(350);}
     else{await page.keyboard.press('ControlOrMeta+a');await page.keyboard.insertText(value);await wait(350);}
     attempt.retry=await page.evaluate(()=>window.fixtureEditors());
    }
   }
   await settle(s=>s.state.searchText===value&&s.state.query===value,'actual search input/model '+value);
   if(target)await getRow(target,'bird-list-search');
  };
  const contains=(r,t)=>r.texts.some(s=>s.includes(t));
  const shot=async label=>{await page.mouse.move(1,1);await wait(200);await page.screenshot({path:path.join(out,name+'-'+label+'.png')});};
  const check=r=>{assert.deepEqual(r.bad,[]);assert.deepEqual(r.errors,[]);assert.deepEqual(bad,[]);assert.deepEqual(pageErrors,[]);assert.equal(r.state.scale,scale)};
  const reportRow={name,states:{},media,bad,pageErrors,inputAttempts:[]};
  const audioSmoke=design==='glass'&&theme==='light'&&width===384&&scale===1;
  const audioState=()=>page.evaluate(()=>{
   for(const el of window.fixtureAudio)if((el.currentSrc||el.src).includes('media-fixture.invalid/audio.wav'))window.fixtureAudioSeen.add(el);
   return [...window.fixtureAudioSeen].map(el=>({paused:el.paused,time:el.currentTime,duration:el.duration}));
  });
  const liveAudio=async(predicate,label)=>{
   for(let i=0;i<60;i++){const rows=await audioState();if(predicate(rows))return rows;await wait(150);}
   throw Error(label+' '+JSON.stringify(await audioState()));
  };
  async function snapshot(label, predicate){const r=await settle(predicate,label);check(r);reportRow.states[label]=r;await shot(label);return r;}
  try{
   await page.goto(origin+'/?'+new URLSearchParams({design,theme,scale}));
   const initial=await snapshot('buildings',r=>inside(r.boxes['bird-mode'])&&r.state.camera&&inside(r.boxes['map-home-search']));
   assert(initial.boxes['bird-mode'][3]-initial.boxes['bird-mode'][1]>=43.5,'mode touch target');
   await click('bird-mode');
   const birds=await snapshot('birds',r=>inside(r.boxes['bird-search-input'])&&inside(r.boxes['bird-nearby'])&&r.reads.some(x=>x.startsWith('/v1/birds/observations')));
   assert.deepEqual(birds.state.camera,initial.state.camera,'mode change moved camera');
   const osm=birds.boxes['map-credits'],credit=birds.boxes['bird-ebird-credit'];
   assert.deepEqual(birds.creditClips,[],'required source names clipped');
   assert(inside(osm)&&inside(credit),'required source targets outside viewport');
   assert(osm[3]-osm[1]>=43.5&&credit[3]-credit[1]>=43.5,'source touch targets');
   assert(!overlaps(osm,credit),'source targets overlap');
   if(credit[1]>=osm[3]){
    assert(!overlaps(osm,birds.boxes['bird-nearby'])&&!overlaps(credit,birds.boxes['bird-nearby']),'stacked credits overlap nearby');
    for(const key of ['map-zoom-in','map-zoom-out','geo-locate'])
     assert(!overlaps(osm,birds.boxes[key])&&!overlaps(credit,birds.boxes[key]),'stacked credits overlap '+key);
   }
   await query('Alcedo','bird-species-king',audioSmoke);
   await snapshot('search-scientific',r=>r.state.searchText==='Alcedo'&&r.texts.includes('1 вид')&&!r.boxes['bird-species-egret']&&clippedIn(r.boxes['bird-species-king'],r.boxes['bird-list-search']));
   await query('Common Kingfisher','bird-species-king',false,true);
   await snapshot('search-english',r=>r.state.searchText==='Common Kingfisher'&&r.texts.includes('1 вид')&&!r.boxes['bird-species-egret']&&clippedIn(r.boxes['bird-species-king'],r.boxes['bird-list-search']));
   await query('зимородок','bird-species-king',true);
   await snapshot('search-russian',r=>r.state.searchText==='зимородок'&&r.texts.includes('1 вид')&&!r.boxes['bird-species-egret']&&clippedIn(r.boxes['bird-species-king'],r.boxes['bird-list-search']));
   if(audioSmoke){
    await query('Alcedo','bird-species-king',true);
    await snapshot('search-typed',r=>r.state.query==='Alcedo'&&r.texts.includes('1 вид')&&!r.boxes['bird-species-egret']&&clippedIn(r.boxes['bird-species-king'],r.boxes['bird-list-search']));
   }
   await click('bird-species-king','bird-list-search');
   const medium=await snapshot('medium',r=>r.state.detent==='medium'&&r.state.settled&&inside(r.boxes['bird-cover'])&&contains(r,'Обыкновенный зимородок'));
   if(audioSmoke){
    await click('bird-voice');
    reportRow.audioPlaying=await liveAudio(rows=>rows.some(a=>!a.paused&&a.time>0&&a.duration>18),'fixture audio did not play');
   }
   const handle=await get('steria-sheet-detent'),travel=medium.state.collapseTravel;
   assert(travel>24,'distinct medium and compact positions');
   const [hx,hy]=center(handle);
   await page.mouse.move(hx,hy);await page.mouse.down();
   // Move one detent, not from the card centre all the way off the screen.
   for(let i=1;i<=14;i++){await page.mouse.move(hx,Math.min(height-3,hy+travel*i/14));await wait(26);}
   await wait(170);await page.mouse.up();
   const compact=await snapshot('compact',r=>r.state.detent==='compact'&&r.state.settled);
   assert.deepEqual(compact.state.camera,medium.state.camera,'collapse moved camera');
   await click('steria-sheet-detent');
   await settle(r=>r.state.detent==='medium'&&r.state.settled,'medium restored');
   const rect=await get('bird-cover');await page.mouse.click(rect[0]+(rect[2]-rect[0])*.35,rect[1]+(rect[3]-rect[1])*.55);
   await snapshot('full',r=>r.state.detent==='full'&&r.state.settled&&contains(r,'Зимородковые'));
   if(audioSmoke){
    for(let i=0;i<16;i++){
     const r=await sample();if(inside(r.boxes['bird-voice-progress']))break;
     await page.mouse.move(width/2,height*.65);await page.mouse.wheel(0,220);await wait(200);
    }
    const progress=await get('bird-voice-progress');
    await page.mouse.click(progress[0]+(progress[2]-progress[0])*.65,center(progress)[1]);
    reportRow.audioSeek=await liveAudio(rows=>rows.some(a=>a.time>=11&&a.time<17),'fixture waveform did not seek');
    // Scroll back to exercise navigation instead of leaving the full sheet in
    // its inner scrolling state.
    await page.mouse.move(width/2,height*.65);await page.mouse.wheel(0,-1800);await wait(350);
    assert(media.some(m=>m.path==='/audio.wav'&&m.method==='GET'),'no audio HTTP request observed');
   }
   await page.keyboard.press('Escape');await settle(r=>r.state.detent==='medium'&&r.state.settled,'return to map card');
   if(audioSmoke){
    if(!(await audioState()).some(a=>!a.paused&&a.time<a.duration-.5))await click('bird-voice');
    reportRow.audioBeforeSwitch=await liveAudio(rows=>rows.some(a=>!a.paused&&a.time<a.duration-.5),'no active clip immediately before switching');
   }
   const beforeSwitch=await sample();
   await click('building-mode');
   const restored=await snapshot('buildings-return',r=>inside(r.boxes['map-home-search'])&&!r.state.detent);
   assert.deepEqual(restored.state.camera,beforeSwitch.state.camera,'return to buildings moved camera');
   if(audioSmoke)reportRow.audioStopped=await liveAudio(rows=>rows.length>0&&rows.every(a=>a.paused),'mode switch did not stop audio');
   await click('bird-mode');await settle(r=>inside(r.boxes['bird-filters']),'bird filters');
   await click('bird-filters');
   await snapshot('filters',r=>contains(r,'Только с голосом')&&contains(r,'Примечательные встречи'));
   // Intersect each actual row with the scrolling viewport before tapping,
   // not the whole device viewport (which includes underlying map controls).
   await click('bird-area','bird-list-filters');
   await getRow('bird-region','bird-list-catalogue');
   await snapshot('area',r=>clippedIn(r.boxes['bird-region'],r.boxes['bird-list-catalogue']));
   await click('bird-region','bird-list-catalogue');
   await getRow('bird-region-TH-84','bird-list-regions');
   await snapshot('regions',r=>clippedIn(r.boxes['bird-region-TH-84'],r.boxes['bird-list-regions']));
   await click('bird-region-TH-84','bird-list-regions');
   await settle(r=>r.state.region==='TH-84','selected province');
   for(let i=0;i<20;i++){
    const r=await sample();if(contains(r,'Давно не видели'))break;
    const b=r.boxes['bird-list-catalogue'];if(!b)throw Error('catalogue list absent');
    await page.mouse.move(...center(b));await page.mouse.wheel(0,160);await wait(240);
   }
   await snapshot('province',r=>r.state.region==='TH-84'&&contains(r,'Давно не видели'));
   await click('bird-close');
   await click('bird-nearby');
   await getRow('bird-place-L1','bird-list-nearby');
   await snapshot('nearby',r=>clippedIn(r.boxes['bird-place-L1'],r.boxes['bird-list-nearby']));
   await click('bird-place-L1','bird-list-nearby');await snapshot('place',r=>r.state.detent==='medium'&&r.state.settled&&contains(r,'Озеро Чавенг'));
   if(audioSmoke){
    await click('bird-detail-close');
    await query('Kingfisher');
    await click('bird-expand','bird-list-search');
    await getRow('bird-species-far','bird-list-search');
    await snapshot('expanded-national',r=>r.state.expanded&&r.state.query==='Kingfisher'&&
     contains(r,'В Таиланде')&&r.reads.some(x=>x.startsWith('/v1/birds/species?region=TH')&&!x.startsWith('/v1/birds/species?region=TH-')));
    await query('');
    await getRow('bird-species-far','bird-list-search');
    await snapshot('expanded-province',r=>r.state.expanded&&r.state.query===''&&contains(r,'Давно не видели'));
    await click('bird-species-far','bird-list-search');
    const old=await snapshot('old-medium',r=>r.state.detent==='medium'&&r.state.settled&&contains(r,'Не видели больше 30 дней'));
    const oldCover=old.boxes['bird-cover'];
    await page.mouse.click(oldCover[0]+(oldCover[2]-oldCover[0])*.35,oldCover[1]+(oldCover[3]-oldCover[1])*.55);
    await snapshot('old-full',r=>r.state.detent==='full'&&r.state.settled&&contains(r,'Не видели больше 30 дней')&&contains(r,'Нет русского названия'));
   }
   reportRow.pass=true;console.log('PASS',name);
  }catch(e){reportRow.error=e.message;reportRow.last=await sample().catch(()=>null);await shot('failure').catch(()=>{});console.error('FAIL',name,e.message);}
  finally{report.push(reportRow);await context.close();fs.writeFileSync(path.join(out,'report.json'),JSON.stringify(report,null,2));}
 }
 try{
  if(reduced)await run('glass','light',384,788,1,2);
  else{
   for(const design of ['glass','classic'])for(const theme of ['light','dark']){
    for(const width of [320,390])for(const scale of [1,1.7])await run(design,theme,width,844,scale);
    await run(design,theme,384,788,1,2);
   }
  }
  assert(report.every(r=>r.pass),report.filter(r=>!r.pass).map(r=>r.name+': '+r.error).join('\n'));
 }finally{await browser.close();await new Promise(r=>server.close(r));}
})().catch(e=>{console.error(e);process.exitCode=1;});
