// 📸 صور وفيديو المادة: إضافة، رئيسية، قص، شيل ورجوع، فيديو، إرسال، المتجر، البيّاع. بيشتغل من check.js (أو لحاله: node tests/media.js)
const L=require('./lib'),fs=require('fs'),path=require('path'),J=x=>JSON.parse(JSON.stringify(x)),SHOT=process.env.SHOTS,I=L.seed.imgs||JSON.parse(fs.readFileSync(path.join(__dirname,'../imgs.json'))),W=ms=>new Promise(r=>setTimeout(r,ms));
module.exports=async(b,ok)=>{const k=L.seed.codes[0],jpg=i=>({name:i+'.jpg',mimeType:'image/jpeg',buffer:Buffer.from(I[i],'base64')}),clip=process.env.CLIP||path.join(__dirname,'clip.mp4');
 const shot=(p,n)=>SHOT&&p.screenshot({path:SHOT+'/'+n+'.png'});
 const idle=p=>p.waitForFunction(k=>!_mm.up[k],k,{timeout:90000});
 for(const vp of['m390','l1366']){const db=J(L.seed.docs),o={browser:b,db,files:{},pub:[]},it=()=>db['meta/products'].data.items[k];db['fin/main']=db['fin/main']||{path:'fin/main',col:'fin',data:{},updated_at:'2026-12-20T00:00:00+00:00'};db['fin/main'].data.catSync={on:true,tier:'price'};
  const c=await L.open(vp,'owner',o),p=c.p,T=vp+' صور المادة: ';try{
  await p.evaluate(()=>{/* الفحص بلا H.264 */_mm.codec='vp9';_mm.acodec='opus'});
  await p.evaluate(async k=>{await loadImgs();show('stock');prodSheet(k)},k);const main0=await p.evaluate(k=>prodImg(k),k);
  await p.setInputFiles('.mm-ph',[1,2,3].map(jpg));await W(300);await idle(p);
  ok(it().mm&&it().mm.length===3&&Object.keys(o.files).filter(x=>/prodimg\/m\//.test(x)).length===6&&await p.evaluate(k=>prodImg(k),k)===main0&&await p.locator('#mmbox .mmt').count()===4,T+'انضافت 3 والرئيسية ما تغيّرت');await W(300);
  ok(o.pub.some(x=>x.code==='~'+k&&JSON.parse(x.img).length===3),T+'المتجر وصله روابطها');
  const[f1,f2,f3]=it().mm,name=it().name;
  await p.click('#mmbox [data-i="2"]');await W(300);ok(await p.locator('#tripzoom .mmt').count()===4&&(await p.textContent('#tripzoom')).includes('3 / 4'),T+'التقليب');await shot(p,vp+'-view');
  {const r=await p.locator('#tripzoom [data-z=st]').boundingBox(),y=r.y+r.height/2,x=r.x+r.width/2;await p.mouse.move(x,y);await p.mouse.down();await p.mouse.move(x-120,y);await p.mouse.up();ok((await p.textContent('#tripzoom')).includes('2 / 4'),T+'السحب بيرجّع صورة');await p.click('#tripzoom .mmt[data-i="2"]')}
  await p.click('#tripzoom [data-z=main]');await idle(p);ok(it().hip===f2&&it().mm.length===3&&!it().mm.includes(f2)&&it().mm[0]===f1&&it().mm[2]===f3&&it().hi>0&&it().name===name,T+'تبديل الرئيسية والقديمة ضلّت');
  await p.click('#tripzoom .mmt[data-i="1"]');await p.click('#tripzoom [data-z=del]');ok(it().mm.length===3,T+'الشيل بيسأل أول');await p.click('#tripzoom [data-z=del]');await p.waitForFunction(k=>S.products[k].mm.length===2,k);ok(it().mx[0].f===f1,T+'انشالت وضلّت بالمشيولين');
  await p.click('#tripzoom .mmt[data-i="1"]');const cf=it().mm[0];await p.click('#tripzoom [data-z=c]');await p.waitForSelector('#cropbox [data-cr=s]');await W(300);await p.click('#cropbox [data-cr=s]');await p.waitForFunction(()=>!document.getElementById('cropbox'));ok(it().mm.length===2&&it().mm[0]!==cf&&it().hip===f2,T+'قص صورة زيادة ما بيلمس الرئيسية');
  await p.click('#mmbox summary');await p.click(`#mmbox [data-act="mm-back"][data-f="${f1}"]`);await p.waitForFunction(k=>S.products[k].mm.length===3,k);ok(it().mm.includes(f1),T+'رجعت المشيولة');
  /* الفيديو */
  await p.setInputFiles('.mm-vd',clip);await W(200);await shot(p,vp+'-prog');await idle(p);const v=it().vd,vf=v&&o.files['prodvid/'+v.f];ok(v&&vf&&vf.t==='video/mp4'&&vf.b.length===v.b&&v.s>=1&&v.po&&o.files['prodimg/'+v.po],T+'الفيديو انصغّر وانرفع '+JSON.stringify(v));await W(300);await shot(p,vp+'-sheet');
  if(process.env.CLIP&&vf)fs.writeFileSync('/tmp/mm/out.mp4',vf.b);
  await p.click('#mmbox .mmt:has(i)');await W(200);await shot(p,vp+'-video');await p.click('#tripzoom .mmplay');await p.waitForFunction(()=>{const v=document.querySelector('#tripzoom video');return v&&v.readyState>=2&&v.videoWidth>0},null,{timeout:15000});ok(true,T+'الفيديو اشتغل');
  await p.evaluate(()=>doBack());ok(await p.evaluate(()=>!document.getElementById('tripzoom')&&!$('#scrim').hidden),T+'زر الرجوع بيسكّر العارض بس');
  ok(!o.pub.some(x=>/\.mp4|prodvid/.test(x.img)),T+'الفيديو ما راح عالمتجر');
  /* تعديل بيانات المادة ما بيضيّعهن */
  await p.evaluate(async k=>{prodForm(k);await saveProdForm($('#mform'))},k);ok(it().mm.length===3&&it().vd&&it().mx.length>0&&it().hip===f2,T+'تعديل المادة حافظ عليهن');
  /* الإرسال */
  await p.evaluate(()=>{window.__sh=[];Object.defineProperty(navigator,'canShare',{value:()=>true,configurable:true});Object.defineProperty(navigator,'share',{value:async d=>{__sh.push(d.files.map(f=>f.type+':'+f.size))},configurable:true})});
  await p.evaluate(k=>shcSheet([k]),k);await W(300);await p.locator('#mmsh').scrollIntoViewIfNeeded();await shot(p,vp+'-send');await p.click('#mmsh [data-t=p]');await W(700);await p.click('#mmsh [data-t=v]');await W(700);const sh=await p.evaluate(()=>__sh);ok(sh.length===2&&sh[0].length===3&&sh[0].every(x=>x.startsWith('image/jpeg'))&&sh[1].length===1&&sh[1][0].startsWith('video/mp4'),T+'إرسال الصور والفيديو '+JSON.stringify(sh));
  await p.click('#mmsh .mmt');ok((await p.textContent('#mmsh [data-t=p]')).includes('(2)'),T+'بتشيل صورة من الإرسال');
  /* النت مقطوع: ولا شي بيضيع */
  o.noUp=true;await p.evaluate(k=>prodSheet(k),k);const before=JSON.stringify(it().mm);await p.setInputFiles('.mm-ph',[jpg(5)]);await W(300);await idle(p);ok(JSON.stringify(it().mm)===before&&(await p.textContent('#toast')).includes('ما انرفعت'),T+'فشل الرفع بينقال وما بيخرّب شي');o.noUp=false;
  ok(await p.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),T+'بلا سحب أفقي');ok(!p.errs.length,T+'بلا أخطاء '+p.errs.join(' | '));
  /* البيّاع: بيشوف وما بيعدّل */
  if(vp==='m390'){const s=await L.open(vp,'sales',{browser:b,db:J(db),files:o.files});try{const r=await s.p.evaluate(k=>{const h=mmBox(k);tripZoom(k,[k]);return{tiles:document.querySelectorAll('#tripzoom .mmt').length,edit:/mm-ph|mm-vd|المشيولين/.test(h)||!!document.querySelector('#tripzoom .mmbar')}},k);ok(r.tiles===5&&!r.edit,T+'البيّاع بيقلّب بلا تعديل '+JSON.stringify(r));ok(!s.p.errs.length,T+'البيّاع بلا أخطاء '+s.p.errs.join('|'))}finally{await s.ctx.close()}}
  }catch(e){await shot(p,vp+'-fail');ok(false,T+String(e).slice(0,400)+' '+p.errs.join('|'))}finally{await c.ctx.close()}}
 /* المتجر: الصور الزيادة بتنطلب بس لما تنفتح المادة */
 {const site=JSON.parse(fs.readFileSync(path.join(__dirname,'../site.json'))),code=site.rows.find(r=>!r.h).c,B='https://ecvzyptrpekgsouhgbdb.supabase.co/storage/v1/object/public/prodimg/m/',T='المتجر: ';
  const c=await b.newContext({viewport:{width:390,height:844},serviceWorkers:'block'}),p=await c.newPage(),er=[],q=[];p.on('pageerror',e=>er.push(String(e)));try{await c.route('**/*',r=>{const u=new URL(r.request().url()),h={'access-control-allow-origin':'*'};
   if(u.hostname==='asb-70.github.io'){const f=path.join(__dirname,'..',u.pathname.replace('/ASB-70/','')||'index.html');return fs.existsSync(f)&&fs.statSync(f).isFile()?r.fulfill({body:fs.readFileSync(f),contentType:{html:'text/html; charset=utf-8',js:'text/javascript',json:'application/json',css:'text/css'}[f.split('.').pop()]||'application/octet-stream'}):r.fulfill({status:404,body:''})}
   if(!u.hostname.endsWith('supabase.co'))return r.abort();if(u.pathname.includes('/prodimg/'))return r.fulfill({body:Buffer.from(I[3],'base64'),contentType:'image/jpeg',headers:h});
   if(u.href.includes('code=eq.')&&u.pathname.endsWith('pub_imgs')){const e=u.searchParams.get('code');q.push(e);return r.fulfill({json:e==='eq.~'+code?[{img:JSON.stringify([B+'a.jpg?v=1',B+'b.jpg?v=1','javascript:alert(1)'])}]:[],headers:h})}
   return r.fulfill({json:u.href.includes('__FX__')?[{code:'__FX__',price:100}]:[],headers:h})});
   await p.goto('https://asb-70.github.io/ASB-70/');await p.waitForSelector('.card');await W(700);ok(!q.length,T+'ولا طلب زيادة وقت الفتح');
   await p.evaluate(c=>openProduct(R.findIndex(r=>r[0]===c)),code);await p.waitForSelector('#ps-mm button');ok(await p.locator('#ps-mm button').count()===3&&q.length===1,T+'الصور الزيادة بصفحة المادة');await p.click('#ps-mm button:nth-child(3)');ok((await p.getAttribute('#psh .ps-img img','src')).includes('b.jpg'),T+'كبسة بتكبّر الصورة');await W(300);{const r=await p.evaluate(()=>{const g=document.querySelector('#psh .ps-img img').getBoundingClientRect();return[g.top,g.bottom,document.getElementById('psh').scrollTop].map(Math.round)});ok(r[0]>=0&&r[1]<=844,T+'الصورة الكبيرة باينة بعد الكبسة '+r)}await shot(p,'store');
   await p.evaluate(c=>openProduct(R.findIndex(r=>r[0]!==c)),code);await W(300);ok(await p.evaluate(()=>document.getElementById('ps-mm').hidden),T+'مادة بلا صور زيادة: ولا شي');ok(!er.length,T+'بلا أخطاء '+er.join('|'))}catch(e){ok(false,T+String(e).slice(0,300))}finally{await c.close()}}
};
if(require.main===module)(async()=>{const b=await require('playwright').chromium.launch();let n=0;await module.exports(b,(c,m)=>{console.log((c?'ok   ':'FAIL ')+m);if(!c)n++});await b.close();process.exit(n?1:0)})();
