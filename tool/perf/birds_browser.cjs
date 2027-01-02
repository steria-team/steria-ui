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
    const players=new Set();window.fixtureAudio=players;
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
  const click=async k=>{const b=await get(k);await page.mouse.click(...center(b));await wait(250);return b};
  const contains=(r,t)=>r.texts.some(s=>s.includes(t));
  const shot=async label=>{await page.mouse.move(1,1);await wait(200);await page.screenshot({path:path.join(out,name+'-'+label+'.png')});};
  const check=r=>{assert.deepEqual(r.bad,[]);assert.deepEqual(r.errors,[]);assert.deepEqual(bad,[]);assert.deepEqual(pageErrors,[]);assert.equal(r.state.scale,scale)};
  const reportRow={name,states:{},media,bad,pageErrors};
  const audioSmoke=design==='glass'&&theme==='light'&&width===384&&scale===1;
  const audioState=()=>page.evaluate(()=>[...window.fixtureAudio].filter(el=>(el.currentSrc||el.src).includes('media-fixture.invalid/audio.wav')).map(el=>({paused:el.paused,time:el.currentTime,duration:el.duration})));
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
   await click('bird-search-input');await page.keyboard.insertText('Alcedo');await wait(350);
   await snapshot('search-scientific',r=>inside(r.boxes['bird-species-king']));
   await page.keyboard.press('ControlOrMeta+a');await page.keyboard.insertText('Common Kingfisher');await wait(350);
   await snapshot('search-english',r=>inside(r.boxes['bird-species-king']));
   await page.keyboard.press('ControlOrMeta+a');await page.keyboard.insertText('зимородок');await wait(350);
   await snapshot('search-russian',r=>inside(r.boxes['bird-species-king']));
   await click('bird-species-king');
   const medium=await snapshot('medium',r=>r.state.detent==='medium'&&inside(r.boxes['bird-cover'])&&contains(r,'Обыкновенный зимородок'));
   if(audioSmoke){
    await click('bird-voice');
    reportRow.audioPlaying=await liveAudio(rows=>rows.some(a=>!a.paused&&a.time>0&&a.duration>18),'fixture audio did not play');
   }
   const cover=medium.boxes['bird-cover'];
   await page.mouse.move(...center(cover));await page.mouse.down();await page.mouse.move(center(cover)[0],height-3,{steps:14});await page.mouse.up();
   const compact=await snapshot('compact',r=>r.state.detent==='compact');
   assert.deepEqual(compact.state.camera,medium.state.camera,'collapse moved camera');
   await click('steria-sheet-detent');
   await settle(r=>r.state.detent==='medium','medium restored');
   const rect=await get('bird-cover');await page.mouse.click(rect[0]+(rect[2]-rect[0])*.35,rect[1]+(rect[3]-rect[1])*.55);
   await snapshot('full',r=>r.state.detent==='full'&&contains(r,'Зимородковые'));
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
   await page.keyboard.press('Escape');await settle(r=>r.state.detent==='medium','return to map card');
   await click('building-mode');
   await snapshot('buildings-return',r=>inside(r.boxes['map-home-search'])&&!r.state.detent);
   if(audioSmoke)reportRow.audioStopped=await liveAudio(rows=>rows.length>0&&rows.every(a=>a.paused),'mode switch did not stop audio');
   await click('bird-mode');await settle(r=>inside(r.boxes['bird-filters']),'bird filters');
   await click('bird-filters');
   await snapshot('filters',r=>contains(r,'Только с голосом')&&contains(r,'Примечательные встречи'));
   // The region and list rows can be below the scrollable sheet at large text.
   for(let i=0;i<16;i++){
    const r=await sample();if(inside(r.boxes['bird-area']))break;
    const b=r.boxes['bird-list-filters'];if(!b)throw Error('no filter scroll body');
    await page.mouse.move(...center(b));await page.mouse.wheel(0,180);await wait(180);
   }
   await click('bird-area');await snapshot('area',r=>inside(r.boxes['bird-region']));
   await click('bird-region');await snapshot('regions',r=>inside(r.boxes['bird-region-TH-84']));
   await click('bird-region-TH-84');await snapshot('province',r=>contains(r,'Сураттани')&&contains(r,'Давно не видели'));
   await click('bird-close');
   await click('bird-nearby');
   await snapshot('nearby',r=>inside(r.boxes['bird-place-L1']));
   await click('bird-place-L1');await snapshot('place',r=>r.state.detent==='medium'&&contains(r,'Озеро Чавенг'));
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
