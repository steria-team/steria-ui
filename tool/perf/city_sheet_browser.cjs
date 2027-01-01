// Real Chromium against the stock release build. All backend responses here
// are fixtures, no production credentials or paid traffic (including POST).
// Only public Flutter renderer/font resources may leave the fixture.
const fs = require('fs');
const path = require('path');
const http = require('http');
const { chromium } = require('playwright');
const assert = require('node:assert/strict');
const root = path.resolve(process.argv[2] || 'build/web');
const out = path.resolve(process.argv[3] || 'city-sheet-browser');
const prior = process.env.PRIOR_VISUAL_ONLY==='1';
fs.mkdirSync(out, {recursive:true});
const types = {'.html':'text/html','.js':'text/javascript','.json':'application/json',
  '.wasm':'application/wasm','.png':'image/png','.svg':'image/svg','.ttf':'font/ttf','.woff2':'font/woff2'};
const server = http.createServer((req,res)=>{
  const name=decodeURIComponent(new URL(req.url,'http://x').pathname);
  const file=path.resolve(root,'.'+(name==='/'?'/index.html':name));
  if (!file.startsWith(root+path.sep)||!fs.existsSync(file)||!fs.statSync(file).isFile()) return res.writeHead(404).end();
  res.writeHead(200,{'content-type':types[path.extname(file)]||'application/octet-stream'});
  fs.createReadStream(file).pipe(res);
});
const city=(id,name,lat,lon)=>({id,name,lat,lon,zoom:13,footprints:true,
  bounds:[lon-.5,lat-.5,lon+.5,lat+.5],building_count:10,snapshot:'2026-12-31',building_research_enabled:true,
  research_enabled:false,photo_search_enabled:false,auto_photo_enabled:false,illustration_enabled:false});
const cities={cities:[city('spb','Санкт-Петербург',59.9343,30.3351),city('samui','Самуи',9.512,100.005),city('msk','Москва',55.75,37.62),city('bangkok','Бангкок',13.75,100.5),city('nyc','Нью-Йорк',40.75,-73.98)]};
// Original deterministic cartographic tile: no network tile fetch and no
// private owner mock imagery. Identical visual density for baseline/candidate.
const fixtureTile=fs.readFileSync(path.join(__dirname,'city-sheet-fixture-map.png'));
const cors={'access-control-allow-origin':'*','access-control-allow-headers':'*','access-control-allow-methods':'GET,HEAD,OPTIONS'};
const wait = ms=>new Promise(r=>setTimeout(r,ms));
(async()=>{
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  const url='http://127.0.0.1:'+server.address().port+'/';
  const origin=new URL(url).origin;
  const browser=await chromium.launch({executablePath:process.env.CHROME,args:['--use-angle=swiftshader','--enable-unsafe-swiftshader']});
  const report=[];
  try {
    for (const [design,theme] of [['glass','light'],['glass','dark'],['classic','light'],['classic','dark']]) {
      const network=[], errors=[],targets=[];
      const context=await browser.newContext({viewport:{width:393,height:852},deviceScaleFactor:1,
        locale:'ru-RU',reducedMotion:'reduce',serviceWorkers:'block'});
      try {
        await context.addInitScript(({design,theme,cities})=>{
          const prefs={'appearance.design':design,'appearance.themeMode':theme,'appearance.animations':false,'appearance.mapStyle':'osm',
            'account.session':'local-fixture-owner','account.provider':'yandex','onboarding.seen':true,
            'release.seenVersion':'99.99.99','location.city':'spb','location.cities':JSON.stringify(cities)};
          for(const [key,value] of Object.entries(prefs)) if(localStorage.getItem('flutter.'+key)===null)
            localStorage.setItem('flutter.'+key,JSON.stringify(value));
        },{design,theme,cities});
        await context.route('**/*',async route=>{
          const req=route.request(), u=new URL(req.url()), method=req.method();
          if(u.origin===origin) {
            if(!['GET','HEAD'].includes(method)){network.push(method+' '+u.pathname);return route.abort();}
            return route.continue();
          }
          network.push(method+' '+u.pathname+(u.pathname==='/v1/map/features'?u.search:''));
          if(method==='OPTIONS')return route.fulfill({status:204,headers:cors});
          if(!['GET','HEAD'].includes(method))return route.abort();
          if (['www.gstatic.com','fonts.gstatic.com','fonts.googleapis.com'].includes(u.hostname) &&
              !req.headers()['authorization']) return route.continue();
          switch(u.pathname){
            case '/v1/auth':return route.fulfill({json:{providers:['yandex']},headers:cors});
            case '/v1/auth/owner':return route.fulfill({json:{owner:true},headers:cors});
            case '/v1/cities':return route.fulfill({json:cities,headers:cors});
            case '/v1/city/houses':return route.fulfill({json:{houses:[],total:0},headers:cors});
            case '/v1/map/features':return route.fulfill({json:{type:'FeatureCollection',truncated:false,features:[{type:'Feature',id:'msk-osm-way-42',properties:{name:'Тестовый дом',source:'osm',has_info:true},geometry:{type:'Polygon',coordinates:[[[37.6197,55.7498],[37.6203,55.7498],[37.6203,55.7502],[37.6197,55.7502],[37.6197,55.7498]]]}}]},headers:cors});
          }
          if(u.hostname==='tile.openstreetmap.org') return route.fulfill({body:fixtureTile,contentType:'image/png',headers:cors});
          return route.fulfill({status:404,headers:cors});
        });
        const page=await context.newPage();
        const cdp=await context.newCDPSession(page);
        await cdp.send('Accessibility.enable');
        const ax=async()=> (await cdp.send('Accessibility.getFullAXTree')).nodes.filter(n=>!n.ignored&&n.name?.value);
        const findAX=async(regex)=>(await ax()).filter(n=>regex.test(n.name.value));
        const waitAX=async(regex)=>{
          for(let i=0;i<60;i++) {
            const found=await findAX(regex);
            if(found.length)return found.find(n=>n.role?.value==='button')||found[0];
            await wait(250);
          }
          throw new Error('AX label not found: '+regex);
        };
        const rectAX=async(node)=>{
          const {model}=await cdp.send('DOM.getBoxModel',{backendNodeId:node.backendDOMNodeId});
          const q=model.border;
          return {q,height:Math.max(q[1],q[3],q[5],q[7])-Math.min(q[1],q[3],q[5],q[7]),width:Math.max(q[0],q[2],q[4],q[6])-Math.min(q[0],q[2],q[4],q[6])};
        };
        const target=async(node,minimum,label)=>{const box=await rectAX(node);targets.push({label,width:box.width,height:box.height,minimum});assert(box.height>=minimum-.5,label+' actual hit height '+box.height);};
        const clickAX=async(node)=>{
          const {q}=await rectAX(node);
          const point={x:(q[0]+q[2]+q[4]+q[6])/4,y:(q[1]+q[3]+q[5]+q[7])/4};
          await page.mouse.click(point.x,point.y);
          return point;
        };
        page.on('pageerror',e=>errors.push(e.message));
        const shot=async(name)=>{
          // Remove transient pointer-hover shading before visual comparison.
          await page.mouse.move(1,1); await wait(100);
          return page.screenshot({path:path.join(out,design+'-'+theme+'-'+name+'.png')});
        };
        try {
          await page.goto(url);
          // Flutter Web accessibility is enabled by the stock accessibility
          // placeholder; not by injecting widget-level test hooks.
          const placeholder=page.locator('flt-semantics-placeholder');
          await placeholder.waitFor({state:'attached',timeout:15000}).catch(()=>{});
          if(await placeholder.count()) {
            // A plain HTMLElement.click has clientX/Y=0. Flutter's mobile
            // semantics gate requires the exact center of its placeholder,
            // like a screen-reader activation, even on some narrow desktop views.
            await placeholder.evaluate(e => {
              const rect=e.getBoundingClientRect();
              e.dispatchEvent(new MouseEvent('click',{bubbles:true,composed:true,cancelable:true,
                clientX:rect.left+rect.width/2,clientY:rect.top+rect.height/2}));
            });
            await wait(400);
          }
          await page.locator('flt-semantics').first().waitFor({state:'attached',timeout:15000});
          // Activating the web accessibility placeholder can leave the classic
          // search control focused. Dismiss that actual transient UI first.
          const searchClose=(await findAX(/^Закрыть поиск$/)).find(n=>n.role?.value==='button');
          if(searchClose){await clickAX(searchClose);await wait(450);}
          const opener=await waitAX(/Санкт-Петербург/);
          if(!prior)await target(opener,44,'city opener search');
          const point=await clickAX(opener);
          for(let i=0;i<9;i++) await page.mouse.click(point.x,point.y);
          await wait(650);
          const positions=/(Короткое|Среднее|Полное) положение/;
          const uniqueHandle=async(expected)=>{
            // Browser semantics can briefly be absent during a frame while
            // the visual sheet settles. Never tolerate duplicate handles.
            const until=Date.now()+3000;
            do {
              const handles=(await findAX(positions)).filter(n=>n.role?.value==='button');
              assert(handles.length<=1,'duplicate actionable sheet handles');
              if(handles.length===1&&expected.test(handles[0].name.value)){
                await target(handles[0],44,'handle '+expected);
                return handles[0];
              }
              await wait(50);
            } while(Date.now()<until);
            assert.fail('exactly one actionable sheet handle did not settle: '+expected);
          };
          let handle=await uniqueHandle(/Среднее положение/);
          assert((await findAX(/Москва/)).some(n=>n.role?.value==='button'),'city list actionable in medium');
          await target(await waitAX(/^Москва$/),48,'medium city row');
          await target(await waitAX(/^Строгая$/),44,'medium accuracy control');
          if(!prior){
            for(const label of ['Санкт-Петербург','Самуи','Москва','Бангкок','Нью-Йорк']) {
              const node=await waitAX(new RegExp('^'+label+'$'));
              await target(node,48,'reference medium '+label);
              const box=await rectAX(node);
              assert(Math.max(...box.q.filter((_,i)=>i%2))<=844.5,'all five rows visible at 393×852');
            }
          }
          await clickAX(await waitAX(/^Строгая$/)); await wait(400);
          assert((await findAX(/Видны только независимо проверенные сведения/)).length>0,'strict explanation updates without search');
          assert.equal(await page.evaluate(()=>JSON.parse(localStorage.getItem('flutter.location.research_accuracy'))),'strict');
          await shot('medium');
          await clickAX(handle); await wait(500);
          handle=await uniqueHandle(/Полное положение/);
          assert((await findAX(/Что значит точность/)).length>0,'full details shown');
          await shot('full');
          await clickAX(handle); await wait(500);
          handle=await uniqueHandle(/Короткое положение/);
          assert.equal((await findAX(/Точность поиска сведений/)).length,0,'compact has no accuracy or long content');
          assert((await findAX(/Санкт-Петербург/)).length>0,'active city visible in compact');
          await target(await waitAX(/^Санкт-Петербург$/),44,'compact city chip');
          await shot('compact');
          await clickAX(handle); await wait(500);
          await uniqueHandle(/Среднее положение/);
          await page.keyboard.press('Escape'); await wait(500);
          assert.equal((await findAX(positions)).length,0,'Escape closes one sheet');
          await clickAX(await waitAX(/Санкт-Петербург/)); await wait(500);
          await uniqueHandle(/Среднее положение/);
          await page.keyboard.press('Escape'); await wait(500);
          assert.equal((await findAX(positions)).length,0);
          // Reference selected Petersburg exactly as in the owner's mockup.
          await clickAX(await waitAX(/^Карта(?: Tab.*)?$/)); await wait(1000);
          await clickAX(await waitAX(/^Санкт-Петербург$/)); await wait(500);
          let refHandle=await uniqueHandle(/Среднее положение/); await shot('reference-medium');
          await clickAX(refHandle); await wait(500);
          refHandle=await uniqueHandle(/Полное положение/); await shot('reference-full');
          await clickAX(refHandle); await wait(500);
          refHandle=await uniqueHandle(/Короткое положение/); await shot('reference-compact');
          await page.keyboard.press('Escape'); await wait(500);
          await clickAX(await waitAX(/^Поиск(?: Tab.*)?$/)); await wait(500);
          // Select Moscow, not Petersburg's legacy map. Verify the exact
          // persisted city and actual imported CityMapPage geometry request.
          await clickAX(await waitAX(/Санкт-Петербург/)); await wait(500);
          handle=await uniqueHandle(/Среднее положение/);
          await clickAX(handle); await wait(500);
          await uniqueHandle(/Полное положение/);
          await clickAX(await waitAX(/^Москва$/)); await wait(800);
          assert.equal(await page.evaluate(()=>JSON.parse(localStorage.getItem('flutter.location.city'))),'msk');
          await clickAX(await waitAX(/^Карта(?: Tab.*)?$/)); await wait(1300);
          assert(network.some(x=>x.startsWith('GET /v1/map/features?')&&new URLSearchParams(x.split('?')[1]).get('city')==='msk'),'actual Moscow geometry request');
          // Shared imported map entry: real drag outside the partial sheet
          // must leave the one sheet open. Deliberate map tap dismisses it.
          const mapOpener=await waitAX(/^Москва$/);
          if(!prior)await target(mapOpener,44,'city opener map');
          await clickAX(mapOpener); await wait(500);
          let mapHandle=await uniqueHandle(/Среднее положение/);
          await shot('map-medium');
          await clickAX(mapHandle); await wait(500);
          mapHandle=await uniqueHandle(/Полное положение/); await shot('map-full');
          await clickAX(mapHandle); await wait(500);
          mapHandle=await uniqueHandle(/Короткое положение/); await shot('map-compact');
          await clickAX(mapHandle); await wait(500);
          await uniqueHandle(/Среднее положение/);
          const mapReads=()=>network.filter(x=>x.startsWith('GET /v1/map/features?'));
          const beforePan=mapReads().length;
          // Use the visible bare map between the status/controls (top) and
          // medium sheet (bottom), not the Classic status card at y=230.
          await page.mouse.move(195,265); await page.mouse.down();
          await page.mouse.move(260,310,{steps:12}); await page.mouse.up(); await wait(850);
          assert(mapReads().length>beforePan,'actual map camera pan requested a new viewport');
          await uniqueHandle(/Среднее положение/);
          await shot('map-medium-panned');
          await page.mouse.click(195,275); await wait(500);
          assert.equal((await findAX(positions)).length,0,'map tap closes city sheet');
          // Short viewport: medium is omitted, full opens and toggles to compact.
          await clickAX(await waitAX(/^Поиск(?: Tab.*)?$/)); await wait(500);
          await page.setViewportSize({width:320,height:852}); await wait(500);
          await clickAX(await waitAX(/^Москва$/)); await wait(500);
          await uniqueHandle(/Среднее положение/); await shot('narrow-medium');
          await page.keyboard.press('Escape'); await wait(500);
          await page.setViewportSize({width:390,height:460}); await wait(500);
          await clickAX(await waitAX(/^Москва$/)); await wait(500);
          handle=await uniqueHandle(/Полное положение/);
          await shot('short-full');
          await clickAX(handle); await wait(500);
          await uniqueHandle(/Короткое положение/);
          await shot('short-compact');
          await page.keyboard.press('Escape'); await wait(500);
          assert.equal((await findAX(positions)).length,0);
          // Wide real renderer: centered sheet retains unwrapped labels at
          // its 640pt cap rather than forcing rows when complete labels fit.
          await page.setViewportSize({width:900,height:844}); await wait(500);
          await clickAX(await waitAX(/^Москва$/)); await wait(500);
          await uniqueHandle(/Среднее положение/);
          assert((await findAX(/^Сбалансированная$/)).length>0);
          for(const name of ['Строгая','Сбалансированная','Расширенная'])await target(await waitAX(new RegExp('^'+name+'$')),44,'wide '+name);
          await shot('wide-medium');
          await page.keyboard.press('Escape'); await wait(500);
          assert.equal((await findAX(positions)).length,0);
          assert.equal(network.filter(x=>/^POST |^PUT |^PATCH |^DELETE /.test(x)).length,0,'zero paid or mutation requests');
          assert.equal(errors.length,0,'browser uncaught errors');
          report.push({design,theme,pass:true,requests:network,errors,targets});
        } catch(error) {
          await shot('failure');
          report.push({design,theme,pass:false,error:String(error),requests:network,errors,targets,
            ax:(await ax()).map(n=>({role:n.role?.value,name:n.name.value})),
            sample:await page.locator('flt-semantics').evaluateAll(els=>els.slice(0,8).map(e=>e.outerHTML.slice(0,2000))),
            placeholder:await page.locator('flt-semantics-placeholder').evaluateAll(els=>els.map(e=>({html:e.outerHTML,rect:e.getBoundingClientRect().toJSON()}))),
            semantics:await page.locator('flt-semantics[aria-label]').evaluateAll(els=>els.map(e=>({label:e.getAttribute('aria-label'),role:e.getAttribute('role')})))});
        }
      } finally { await context.close(); }
    }
  } finally {
    await browser.close(); server.close();
    fs.writeFileSync(path.join(out,'report.json'),JSON.stringify(report,null,2));
    console.log(JSON.stringify(report,null,2));
  }
  assert(report.length===4&&report.every(r=>r.pass),'city sheet Chromium checks failed');
})().catch(error=>{console.error(error);process.exit(1)});
