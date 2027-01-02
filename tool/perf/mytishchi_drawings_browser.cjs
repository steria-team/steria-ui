// Real Chromium acceptance for the existing, isolated Mytishchi Web fixture.
// Its application requests terminate in MockClient; deny any non-loopback HTTP.
const fs = require('node:fs');
const path = require('node:path');
const http = require('node:http');
const assert = require('node:assert/strict');
const { chromium } = require('playwright');
const root = path.resolve(process.argv[2] || 'build/mytishchi-drawings-qa');
const out = path.resolve(process.argv[3] || 'mytishchi-browser-evidence');
fs.mkdirSync(out, { recursive: true });
const types = { '.html':'text/html', '.js':'text/javascript', '.mjs':'text/javascript',
  '.json':'application/json', '.wasm':'application/wasm', '.png':'image/png',
  '.webp':'image/webp', '.svg':'image/svg+xml', '.ttf':'font/ttf', '.woff2':'font/woff2' };
const wait = ms => new Promise(resolve => setTimeout(resolve, ms));
const labels = {
  classic: /^ИИ(?:$|[\s,]+Находит)/,
  beta: /^ИИ Бета(?:$|[\s,]+Новый)/,
  approximate: /^ИИ по описанию(?:$|[\s,]+Примерный)/,
};
const captions = {
  classic: /Создано ИИ · примерный вид/,
  beta: /Создано ИИ Бета · примерный вид/,
  approximate: /ИИ по описанию · примерный вид, не фото/,
};
(async () => {
  const server = http.createServer((req,res) => {
    const p = decodeURIComponent(new URL(req.url,'http://localhost').pathname);
    const file = path.resolve(root,'.'+(p==='/'?'/index.html':p));
    if (!file.startsWith(root+path.sep) || !fs.existsSync(file) || !fs.statSync(file).isFile()) {
      res.writeHead(404).end(); return;
    }
    res.writeHead(200, {'content-type':types[path.extname(file)] || 'application/octet-stream'});
    fs.createReadStream(file).pipe(res);
  });
  await new Promise(resolve => server.listen(0,'127.0.0.1',resolve));
  const origin = 'http://127.0.0.1:'+server.address().port;
  const browser = await chromium.launch({executablePath:process.env.CHROME,headless:true,
    args:['--no-sandbox','--use-angle=swiftshader','--enable-unsafe-swiftshader','--disable-dev-shm-usage']});
  const report = [];
  async function run(design, mode, accuracy) {
    const width = design==='glass'?320:390, height=844;
    const theme=design==='glass'?'dark':'light';
    const name=design+'-'+mode+(accuracy?'-'+accuracy:''), checks=[],errors=[],upstream=[];
    const ctx=await browser.newContext({viewport:{width,height},deviceScaleFactor:1,locale:'ru-RU',
      reducedMotion:'reduce',serviceWorkers:'block'});
    await ctx.route('**/*',async route=>{
      const url=new URL(route.request().url());
      if(url.origin===origin || ['data:','blob:'].includes(url.protocol)) return route.continue();
      upstream.push(route.request().method()+' '+url.origin+url.pathname);
      return route.abort();
    });
    const page=await ctx.newPage();
    page.on('pageerror', e=>errors.push(e.message));
    const cdp=await ctx.newCDPSession(page);
    await cdp.send('Accessibility.enable');
    const ax=async()=>(await cdp.send('Accessibility.getFullAXTree')).nodes.filter(n=>!n.ignored&&n.name?.value);
    const names=async()=>(await ax()).map(n=>n.name.value);
    const matches=async re=>(await ax()).filter(n=>re.test(n.name.value));
    const eventually=async(fn,label,tries=60)=>{
      for(let i=0;i<tries;i++){const result=await fn();if(result)return result;await wait(200);}
      throw Error('Missing '+label+' '+JSON.stringify(await names()));
    };
    const get=async(re)=>eventually(async()=>{
      const hits=await matches(re);
      return hits.find(n=>['button','tab','switch','checkbox'].includes(n.role?.value))||hits[0];
    },String(re));
    const top=async()=>{await page.mouse.move(width*.5,height*.55);await page.mouse.wheel(0,-2400);await wait(350);};
    const click=async(re)=>{
      for(let i=0;i<8;i++){
        const hits=await matches(re);
        const nodes=[...hits.filter(n=>['button','tab','switch','checkbox'].includes(n.role?.value)),...hits];
        for(const n of nodes){
          let q;try{q=(await cdp.send('DOM.getBoxModel',{backendNodeId:n.backendDOMNodeId})).model.border;}catch{}
          if(!q)continue;
          const x=(q[0]+q[4])/2,y=(q[1]+q[5])/2;
          if(x>=0&&x<=width&&y>=0&&y<height-12){
            await page.mouse.click(x,y);await wait(250);return;
          }
        }
        await page.mouse.move(width*.6,height*.65);await page.mouse.wheel(0,350);await wait(250);
      }
      throw Error('Unreachable '+re+' '+JSON.stringify(await names()));
    };
    const shot=async label=>{await page.mouse.move(1,1);await wait(250);await page.screenshot({path:path.join(out,name+'-'+label+'.png')});};
    const counters=async()=>{const n=await get(/GET: \d+ · POST: \d+ · blocked: \d+/);
      const m=n.name.value.match(/GET: (\d+) · POST: (\d+) · blocked: (\d+)/);
      return {get:+m[1],post:+m[2],blocked:+m[3],ready:n.name.value.includes('сервер: ready')};};
    const settled=async post=>eventually(async()=>{const c=await counters();return c.post===post&&c.blocked===0&&c;},'POST tally '+post);
    const noOwnerActions=async()=>assert(!(await names()).some(n=>/Нарисовать|Проверить состояние|Промпт/.test(n)),
      'guest or blocked card exposes owner actions: '+JSON.stringify(await names()));
    const showKinds=async()=>{await top();await click(/^(Нарисовать|Ещё)$/);await get(/Как нарисовать\?/);};
    const saved=async kind=>{await get(captions[kind]);await shot('saved-'+kind);};
    const reopen=async()=>{await top();await click(/^Переоткрыть карточку$/);await wait(350);};
    try {
      await page.goto(origin+'/?'+new URLSearchParams({mode,design,theme,motion:'off',...(accuracy?{accuracy}:{})}));
      const placeholder=page.locator('flt-semantics-placeholder');await placeholder.waitFor({state:'attached',timeout:15000}).catch(()=>{});
      if(await placeholder.count())await placeholder.evaluate(e=>{const r=e.getBoundingClientRect();e.dispatchEvent(new MouseEvent('click',{bubbles:true,composed:true,cancelable:true,clientX:r.left+r.width/2,clientY:r.top+r.height/2}));});
      if(mode.endsWith('-samuioperator')){
        await get(/Локальная QA-проверка · Самуи/);
        const rows = [
          ['Chaweng Bliss','17/37 Chaweng Beach','Chaweng Bliss Bungalow','точка внутри контура'],
          ['First Bungalow','4/6 Moo 3 Chaweng Beach','First Bungalow Beach Resort','одноимённый контур'],
          ['Crystal Bay','205 Moo 4, Had Thongtakian','Crystal Bay Beach Resort','точка OSM внутри контура и одноимённая точка Overture рядом'],
        ];
        for(const [i,[label,value,title,match]] of rows.entries()){
          await top();await click(new RegExp('^'+label+'$'));
          await get(/Год неизвестен|Пока неизвестно/);
          await get(/Адрес места \(не здания\)/);
          await get(new RegExp(value));
          await shot('samuioperator-'+i+'-expanded');
          await click(/Надёжность сведений:/);
          await click(/Адрес места \(не здания\)/);
          await get(new RegExp(title+' — официальный сайт'));
          await get(/публичное место или территория, не отдельное здание/);
          await get(new RegExp(match));
          await get(/адрес здания не установлен/);
          assert(!(await names()).some(s=>s.includes('GERS:')),'operator incorrectly displays GERS');
          await shot('samuioperator-'+i+'-source');
          await page.keyboard.press('Escape');await wait(350);
          await page.keyboard.press('Escape');await wait(350);
        }
        for(const label of ['Сбалансированная','Строгая']){
          await top();await click(new RegExp('^'+label));
          const n=await names();
          assert(!n.some(v=>v.includes('205 Moo 4')),'operator address leaked on card');
          await click(/Надёжность сведений:/);
          await get(/Скрыто точностью/);
          assert(!(await names()).some(v=>v.includes('205 Moo 4')||v.includes('Crystal Bay Beach Resort — официальный сайт')),'hidden operator source leaked in cat');
          await shot('samuioperator-hidden-'+label);
          await click(/^Закрыть$/);await wait(350);
        }
        await top();await click(/^Расширенная/);
        await get(/205 Moo 4/);
        const count=await counters();assert(count.get===1&&count.post===0&&count.blocked===0,'operator evidence read-only');
        checks.push('three exact official operator site addresses, separate from building/year; source, match, no GERS; expanded→balanced→strict→expanded; guest/owner parity; synthetic auth only');
      } else {
      await get(/Локальная QA-проверка · Мытищи/);
      if(mode.endsWith('-photosupp')){
        const guest=mode.startsWith('guest-');
        const photoLoaded=async()=>{await get(/Прокси фото загружен/);await get(/Синтетическое изображение для проверки точного прокси/);};
        const closeModal=async()=>{await click(/^Закрыть$/);await wait(350);await top();};
        const scrollEvidence=async()=>{await page.mouse.move(width*.5,height*.72);for(let i=0;i<6;i++){await page.mouse.wheel(0,460);await wait(180);}};
        await get(/^Мытищи, Юбилейная улица, 18$/);await photoLoaded();
        await get(/Год неизвестен|Пока неизвестно/);
        await click(/Надёжность сведений:/);await scrollEvidence();
        await get(/scriper, CC BY-SA 4.0, Домофото/);
        await get(/Дата по источнику: 25 декабря 2024 г./);
        await get(/Историческое фото: здание в процессе строительства/);
        await get(/Это не современный фасад/);await get(/центральная красная башня/);
        await get(/Текущий внешний вид не подтверждён/);await get(/Условия лицензии/);
        await shot('photosupp-domofoto-history');
        await closeModal();
        await click(/^Строгая/);await photoLoaded();
        await click(/^Расширенная/);
        if(design==='glass'&&guest){
          await top();await click(/^Новомытищинский, 86 к4$/);await photoLoaded();
          await click(/Надёжность сведений:/);await scrollEvidence();
          await get(/scriper, CC BY-SA 4.0, Домофото/);
          await get(/Дата по источнику: 18 марта 2026 г./);
          await shot('photosupp-domofoto-rf-alias');await closeModal();
        }
        const [chip,year,candidate,periodLabel]=design==='glass'
          ? (guest?['Дача Репневых','1910-е годы',null,'Период строительства по источнику, не точный год']
                  :['Дом Стеженского','конец XIX – начало XX вв.',null,'Период строительства по источнику, не точный год'])
          : (guest?['Водонапорная башня','1896–1898','Мытищи, улица Колонцова, строение 4/95','Диапазон лет постройки по источнику']
                  :['Матросова, 3','1949','Мытищи, 1-й проезд Матросова, 3','Год постройки по источнику']);
        await top();await click(new RegExp('^'+chip+'$'));await photoLoaded();
        await eventually(async()=> (await names()).some(n=>n.includes(year)),year);
        if(candidate){await get(/^Здание(?: без названия)?$/);await get(/Адрес по источнику/);await eventually(async()=> (await names()).some(n=>n.includes(candidate)),candidate);}
        await shot('photosupp-period-expanded');
        await click(/Надёжность сведений:/);await click(/Год постройки/);
        await get(new RegExp(periodLabel));await get(/исторический факт не подтверждён независимо/);
        if(chip==='Дом Стеженского')await get(/приложение 1 — конец XIX в\./);
        await shot('photosupp-period-evidence');
        await page.keyboard.press('Escape');await wait(350);
        if(candidate){
          await click(/Адрес по источнику/);await get(/исходный адрес на карте не изменён/);
          await shot('photosupp-recovered-address-evidence');
          await page.keyboard.press('Escape');await wait(350);
        }
        if(chip==='Матросова, 3'){
          await scrollEvidence();await get(/salech hcelas, CC BY 3.0, Викисклад/);
          await get(/дата первоначальной загрузки файла на вики/);
          await get(/Дата съёмки не указана в источнике/);
          assert(!(await names()).some(n=>n.includes('Дата съёмки по источнику: 18 марта')),'upload date mislabelled as capture');
          await shot('photosupp-upload-not-capture');
        }
        await closeModal();
        await click(/^Строгая/);await photoLoaded();
        await get(/Год скрыт точностью|Год постройки: скрыто настройкой точности/);
        if(candidate)assert(!(await names()).some(n=>n.includes(candidate)),'context address leaked in strict card');
        await shot('photosupp-period-strict');
        if(candidate){
          await click(/Надёжность сведений:/);await scrollEvidence();
          await get(/Оригинал фотографии/);
          assert(!(await names()).some(n=>n.includes(candidate)),'hidden source address leaked through photo scope');
          await shot('photosupp-strict-photo-candidate-hidden');await closeModal();
        }
        await top();await click(/^Сбалансированная/);
        await eventually(async()=> (await names()).some(n=>n.includes(year)),year);
        if(candidate)assert(!(await names()).some(n=>n.includes(candidate)),'context address leaked in balanced card');
        await top();await click(/^Расширенная/);
        if((design==='glass'&&!guest)||(design==='classic'&&guest)){
          await top();await click(/^Дом Советов$/);await photoLoaded();
          await get(/^Мытищи, улица Абрамова, 1\/15$/);await get(/Год неизвестен|Пока неизвестно/);
          await get(/Мытищи, улица Колонцова, 15/);
          assert.equal((await names()).some(n=>n.includes('Можно поискать в интернете')),!guest,'source address suppressed missing-year search or exposed guest search');
          await shot('photosupp-court-two-addresses');
          await top();await click(/^Строгая/);
          await get(/^Мытищи, улица Абрамова, 1\/15$/);
          assert(!(await names()).some(n=>n.includes('Мытищи, улица Колонцова, 15')),'alternate court address leaked in strict mode');
          await shot('photosupp-court-strict');
          await click(/Надёжность сведений:/);await scrollEvidence();await get(/Оригинал фотографии/);
          assert(!(await names()).some(n=>n.includes('Колонцова, 15')),'alternate court address leaked via photo scope');
          await shot('photosupp-court-strict-photo-scope');await closeModal();
        }
        await top();const count=await counters();
        assert(count.get>=3 && count.post===0 && count.blocked===0,'only exact synthetic auth/media GETs permitted');
        checks.push('actual exact-proxy synthetic image loaded; Domofoto historical attribution and source; year/period literal and evidence; contextual address only expanded; upload not capture when applicable; court year stays unknown; role parity; no POST, upstream, errors');
      } else if(mode.endsWith('-cityyear')){
        const guest=mode.startsWith('guest-');
        await get(/^Мытищи, Тенистый бульвар, 3$/);
        await get(/Пока неизвестно/);
        await settled(0);
        const unknownCard=async expanded=>{
          await get(/Пока неизвестно/);
          const n=await names();
          assert.equal(n.some(s=>s.includes('2022')),expanded,'candidate mode mismatch');
          assert(!n.some(s=>s.includes('2023-01-10')),'raw date escaped the cat');
          assert(!n.some(s=>/Искали, карточку дополнили|Нашли:/.test(s)),'contextual date counted as a found year');
          assert.equal(n.some(s=>s.includes('Можно поискать в интернете')),!guest,'raw date suppressed missing-year search or exposed guest search');
        };
        await unknownCard(true);
        await shot('cityyear-unknown-main-expanded');
        await click(/Надёжность сведений:/);
        await click(/Дата из OpenStreetMap \(start_date\)/);
        await get(/2023-01-10/);
        await get(/OpenStreetMap: дата start_date, не год постройки/);
        await get(/Область: исходная дата контура OpenStreetMap/);
        await get(/Точность: Исходная дата start_date из OpenStreetMap, не год постройки/);
        await shot('cityyear-raw-osm-evidence');
        await page.mouse.move(width*.5,height*.71);await page.mouse.wheel(0,560);await wait(300);
        await get(/ODbL/);await shot('cityyear-osm-license');
        await page.keyboard.press('Escape');await wait(350);
        await page.keyboard.press('Escape');await wait(350);
        for(const label of ['Сбалансированная','Строгая']){
          await top();await click(new RegExp('^'+label));
          await unknownCard(false);
          await click(/Надёжность сведений:/);
          await page.mouse.move(width*.5,height*.71);
          for(let i=0;i<4;i++){await page.mouse.wheel(0,360);await wait(180);}
          await get(/Дата из OpenStreetMap \(start_date\)/);
          assert(!(await names()).some(s=>s.includes('2023-01-10')),'hidden source leaked through cat');
          await get(/Скрыто точностью/);
          await shot('cityyear-hidden-'+label);
          await click(/^Закрыть$/);await wait(350);
        }
        await top();await click(/^Расширенная/);await unknownCard(true);
        await top();await click(/^Улица Мира, 37$/);
        await get(/^Мытищи, улица Мира, 37$/);
        await get(/^2020$/);
        assert(!(await names()).some(s=>s.includes('2020-01-15')),'raw date duplicated primary year');
        await click(/Надёжность сведений:/);
        await click(/Дата из OpenStreetMap \(start_date\)/);
        await get(/2020-01-15/);await get(/не год постройки/);
        await shot('cityyear-known-main-raw-evidence');
        await page.keyboard.press('Escape');await wait(350);
        await page.keyboard.press('Escape');await wait(350);await top();
        const count=await counters();assert(count.get>=1 && count.post===0 && count.blocked===0,'citywide evidence must only read synthetic auth');
        checks.push('exact reviewed examples; contextual OSM literal and source only inside cat; expanded→balanced→strict→expanded; real primary year separate; missing-year search preserved; synthetic guest/owner auth only');
      } else if(mode.endsWith('-reviewed')){
        const expanded=accuracy==='expanded', guest=mode.startsWith('guest-');
        await get(/^Мытищи, улица Веры Волошиной, 68$/);
        await get(/Пока неизвестно/);
        await get(/Год постройки/i);
        await settled(0);
        const onCard=await names();
        assert.equal(onCard.some(n=>n.includes('1997')),expanded,'candidate leaking into or missing from accuracy mode');
        assert(!onCard.some(n=>/Искали, карточку дополнили|Нашли:/.test(n)),'candidate became a false found result');
        assert.equal(onCard.some(n=>n.includes('Можно поискать в интернете')),!guest,'candidate suppressed missing year or exposed guest search');
        await shot('candidate');
        if(expanded){
          await click(/Надёжность сведений:/);
          await click(/Возможный год постройки/);
          await get(/этажность в источниках расходится/i);
          await get(/исторический факт не подтверждён независимо/i);
          await shot('floor-mismatch-evidence');
          await page.keyboard.press('Escape');await wait(350);
          await page.keyboard.press('Escape');await wait(350);
          await top();
          await click(/^Дом № 12$/);
          await get(/^Мытищи, улица Веры Волошиной, 12$/);
          await get(/2014 или 2015/);await get(/Пока неизвестно/);
          assert(!(await names()).some(n=>/Искали, карточку дополнили|Нашли:/.test(n)));
          await shot('conflict');
        }
        await top();await click(/^Дом № 37$/);
        await get(/^Мытищи, улица Веры Волошиной, 37$/);
        if(accuracy==='strict') await get(/Год постройки: скрыто настройкой точности/);
        else await get(/^2017$/);
        await click(/Надёжность сведений:/);
        await page.mouse.move(width*.5,height*.72);
        for(let i=0;i<6;i++){await page.mouse.wheel(0,460);await wait(180);}
        await get(/Gennady Grachev, CC BY 2.0/);
        await get(/Дата съёмки по источнику: 2016-10-12/);
        await get(/Историческое фото: здание в процессе строительства в 2016 году/);
        await get(/Текущий внешний вид не подтверждён/);
        await get(/Условия лицензии/);
        await shot('historic-attribution');
        // The modal intentionally hides the background accessibility tree.
        await click(/^Закрыть$/);await wait(350);await top();
        const count=await counters();assert(count.get>=1 && count.post===0 && count.blocked===0, 'reviewed evidence must read only synthetic authentication');
        checks.push('synthetic role only; candidate and conflict stay contextual; primary year missing; strict filtering; dated construction photo and attribution; GET synthetic auth only');
      } else {
      await get(/Мытищи, улица Борисовка, 28/);
      await settled(0);
      if(mode==='owner-unknown'){
        await get(/^Нарисовать$/);await showKinds();
        for(const re of Object.values(labels)) await get(re);
        await shot('chooser');await page.keyboard.press('Escape');await wait(350);
        assert.equal((await counters()).post,0);
        await showKinds();await click(design==='glass'?labels.beta:labels.classic);
        await get(/Проверить состояние/);await settled(1);await shot('unknown');
        await click(/^Проверить состояние$/);await settled(1);
        await reopen();await showKinds();await get(labels.approximate);
        assert(!(await matches(labels.classic)).length,'classic retry offered after lost result');
        assert(!(await matches(labels.beta)).length,'beta retry offered after lost result');
        await page.keyboard.press('Escape');await wait(350);await settled(1);
        await top();await click(/^QA: сохранить рисунки$/);await reopen();
        for(const kind of ['classic','beta','approximate']){
          await get(labels[kind]);await click(labels[kind]);await saved(kind);
          await settled(1);
        }
        checks.push('three options; cancellation GET-only; one explicit mocked POST; unknown recovery GET-only; paired retry excluded; ready variants');
      } else if(mode==='guest-cached'){
        for(const kind of ['classic','beta','approximate']){
          await get(labels[kind]);await click(labels[kind]);await saved(kind);await noOwnerActions();await settled(0);
        }
        await top();const before=await counters();await click(theme==='dark'?/^Светлая$/:/^Тёмная$/);
        assert.deepEqual(await counters(),before,'theme toggle sent request');
        await reopen();await get(captions.classic);await noOwnerActions();await settled(0);
        checks.push('guest cached all three; no owner actions; theme switch no HTTP; reopen GET-only');
      } else if(mode==='guest-running'){
        await get(/Рисунка пока нет/);await noOwnerActions();const before=await settled(0);
        await wait(8500);assert.deepEqual(await counters(),before,'guest polled unfinished drawing');
        await shot('running');checks.push('guest pending shows no owner/poll actions; no HTTP polling');
      } else {
        await get(/Рисунки по описанию пока недоступны/);await noOwnerActions();await settled(0);
        await shot('blocked');checks.push('server refusal respected without request');
      }
      }
      }
      assert.deepEqual(upstream,[],'external browser network');assert.deepEqual(errors,[],'page errors');
      const record={name,checks,counters:await counters(),upstream,errors};
      report.push(record);console.log('PASS',JSON.stringify(record));
    } catch(e) {
      await shot('failure').catch(()=>{});
      console.error(name,e.message,JSON.stringify(await names()));
      report.push({name,checks,error:e.message,counters:await counters().catch(()=>null),upstream,errors});
      throw e;
    } finally { await ctx.close();fs.writeFileSync(path.join(out,'report.json'),JSON.stringify(report,null,2)); }
  }
  try{
    for(const design of ['glass','classic'])
      for(const mode of ['owner-unknown','guest-cached','guest-running','owner-blocked'])await run(design,mode);
    for(const design of ['glass','classic'])
      for(const mode of ['owner-reviewed','guest-reviewed'])
        for(const accuracy of ['strict','balanced','expanded'])await run(design,mode,accuracy);
    for(const design of ['glass','classic'])
      for(const mode of ['owner-cityyear','guest-cityyear'])await run(design,mode,'expanded');
    for(const design of ['glass','classic'])
      for(const mode of ['owner-photosupp','guest-photosupp'])await run(design,mode,'expanded');
    for(const design of ['glass','classic'])
      for(const mode of ['owner-samuioperator','guest-samuioperator'])await run(design,mode,'expanded');
  } finally { await browser.close();await new Promise(resolve=>server.close(resolve)); }
  // Additional isolated actual-browser banner matrix uses the same already
  // compiled test entry and does not alter or skip any preceding case.
  require('node:child_process').execFileSync(process.execPath, [
    path.join(__dirname,'samui_banner_browser.cjs'), root, path.join(out,'samui-banner'),
  ], {stdio:'inherit'});
})().catch(e=>{console.error(e);process.exitCode=1;});
