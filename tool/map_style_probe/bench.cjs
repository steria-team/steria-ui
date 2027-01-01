const { chromium } = require('playwright');
const { spawn } = require('child_process');
const fs = require('fs');
const assert = require('assert/strict');
(async () => {
  const server = spawn('python3', ['-m','http.server','8765','--bind','127.0.0.1','--directory','build/web'], {stdio:'ignore'});
  fs.mkdirSync('evidence', {recursive:true});
  const result = [];
  let browser;
  try {
    await new Promise(r => setTimeout(r, 500));
    browser = await chromium.launch({executablePath:process.env.CHROME, headless:true, args:['--no-sandbox','--disable-dev-shm-usage','--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader']});
    for (const [i, mode] of ['osm','paper','paper','osm','offline'].entries()) {
      const context = await browser.newContext({viewport:{width:390,height:700},deviceScaleFactor:1});
      const page = await context.newPage();
      const requests = [], errors = [];
      if (mode==='offline') await page.route('https://tiles.openfreemap.org/**', route => route.abort());
      page.on('response', r => {const url=new URL(r.url());if (/openfreemap|openstreetmap/.test(url.hostname))requests.push({host:url.hostname,path:url.pathname,status:r.status()});});
      page.on('requestfailed', r => errors.push({host:new URL(r.url()).hostname,reason:r.failure()?.errorText}));
      page.on('pageerror', e => errors.push({page:e.message}));
      page.on('console', m => {if(m.type()==='error')errors.push({console:m.text().slice(0,300)});});
      await page.goto('http://127.0.0.1:8765/?mode='+mode,{waitUntil:'domcontentloaded'});
      const expected = mode === 'osm' ? 'osm' : mode === 'offline' ? 'fallback' : 'vector';
      let state;
      try {await page.waitForFunction(v => document.documentElement.getAttribute('data-map-state')===v,expected,{timeout:70000});}
      catch (_) {}
      state=await page.getAttribute('html','data-map-state');
      await page.waitForTimeout(12000);
      const file=`evidence/${mode}-${i}.png`;
      await page.screenshot({path:file});
      if(mode!=='offline'){
        await page.evaluate(()=>{window.frameTimes=[];let prev=performance.now();function track(t){window.frameTimes.push(t-prev);prev=t;if(window.frameTimes.length<500)requestAnimationFrame(track)};requestAnimationFrame(track);});
        for(let j=0;j<4;j++){await page.mouse.move(175,320);await page.mouse.down();await page.mouse.move(220,355,{steps:12});await page.mouse.up();await page.mouse.move(220,355);await page.mouse.down();await page.mouse.move(175,320,{steps:12});await page.mouse.up();}
        await page.waitForTimeout(800);
      }
      const frames=await page.evaluate(()=>window.frameTimes||[]);const sorted=frames.slice().sort((a,b)=>a-b);
      const item={mode,state,expected,frames:frames.length,p50:sorted[Math.floor(sorted.length/2)],p95:sorted[Math.floor(sorted.length*.95)],over33:frames.filter(n=>n>33.4).length,requests,errors};
      result.push(item);fs.writeFileSync('evidence/result.json',JSON.stringify(result,null,2));
      await context.close();
      console.log(JSON.stringify({mode,state,expected,frames:item.frames,p95:item.p95,vectorRequests:requests.filter(r=>r.status===200&&r.host.includes('openfreemap')&&r.path.endsWith('.pbf')).length,osmRequests:requests.filter(r=>r.status===200&&r.host.includes('openstreetmap')).length,errors:errors.slice(0,5)}));
    }
    for(const r of result){
      assert.equal(r.state,r.expected,r.mode+' visible state mismatch');
      if(r.mode==='paper')assert(r.requests.some(x=>x.status===200&&x.host.includes('openfreemap')&&/planet.*pbf$/.test(x.path)),'no real vector tiles');
      else assert(r.requests.some(x=>x.status===200&&x.host.includes('openstreetmap')),'no real raster tiles');
    }
  } finally {
    if(browser) await browser.close();
    server.kill();
  }
})().catch(e=>{console.error(e);process.exitCode=1});
