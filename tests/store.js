// فحص المتجر (index.html): بيفتح بسرعة بلا ملف الصور الكبير، الأسعار بالليرة بس، وإذا الصورة الخفيفة أو السيرفر ناقص بيضل شغّال. ومعه عمل الصور الخفيفة بالبرنامج (thumbUp).
const fs=require('fs'),path=require('path'),ROOT=path.join(__dirname,'..')+'/',T={html:'text/html; charset=utf-8',js:'text/javascript',json:'application/json',css:'text/css'};
const site=JSON.parse(fs.readFileSync(ROOT+'site.json')),vis=site.rows.filter(r=>!r.h),JPG=Buffer.from(JSON.parse(fs.readFileSync(ROOT+'imgs.json'))[0],'base64'),H='https://ecvzyptrpekgsouhgbdb.supabase.co/storage/v1/object/public/prodimg/',cors={'access-control-allow-origin':'*','access-control-allow-headers':'*'};
const nk=c=>String(c).trim().replace(/\s+/g,'/').toUpperCase(),TB={pub_prices:vis.map(r=>({code:r.c,price:+r.p})),pub_stock:vis.map(r=>({code:nk(r.c),has:true})),pub_items:[],pub_imgs:vis.map(r=>({code:'!'+nk(r.c),img:H+encodeURIComponent(nk(r.c).replace(/[^\w.-]+/g,'_'))+'.jpg?v=5'}))};
module.exports=async(b,ok)=>{
 const open=async(vp,o={})=>{const c=await b.newContext({viewport:vp,serviceWorkers:'block'}),p=await c.newPage();p.errs=[];p.urls=[];p.on('pageerror',e=>p.errs.push(String(e).slice(0,200)));
  await c.route('**/*',r=>{const u=new URL(r.request().url()),s=u.href;p.urls.push(s);
   if(u.hostname==='asb-70.github.io'){const f=u.pathname.replace('/ASB-70/','')||'index.html';return fs.existsSync(ROOT+f)?r.fulfill({body:fs.readFileSync(ROOT+f),contentType:T[f.split('.').pop()]||'application/octet-stream'}):r.fulfill({status:404,body:''})}
   if(!u.hostname.endsWith('supabase.co')||o.down)return r.abort();
   if(s.includes('/prodimg/'))return o.noThumb&&s.includes('/prodimg/t/')?r.fulfill({status:400,body:'{}'}):r.fulfill({body:JPG,contentType:'image/jpeg',headers:cors});
   const t=u.pathname.split('/').pop();let d=TB[t]||[];if(s.includes('__FX__'))d=[{code:'__FX__',price:100}];return r.fulfill({json:d,headers:cors})});
  await p.goto('https://asb-70.github.io/ASB-70/');await p.waitForSelector('.card',{timeout:20000});await p.waitForTimeout(700);return p};
 const first=p=>p.evaluate(()=>{const i=document.querySelector('.card img');return{src:i.src,w:i.naturalWidth,n:R.length,no:R.filter((r,k)=>!imgU(k)).length,price:document.querySelector('.card .price').textContent,usd:/\$/.test(document.body.innerText)}});
 for(const [n,vp] of [['m390',{width:390,height:844}],['l1366',{width:1366,height:768}]]){const p=await open(vp),s=await first(p);
  ok(s.n===vis.length&&!s.no&&s.w>0&&/prodimg\/t\//.test(s.src)&&/ل\.س/.test(s.price)&&!s.usd,`المتجر ${n}: أصناف وأسعار بالليرة وصور خفيفة ${JSON.stringify(s)}`);
  ok(!p.urls.some(u=>u.includes('imgs.json')),`المتجر ${n}: ما نزّل ملف الصور الكبير`);
  await p.evaluate(()=>openProduct(0));ok(await p.evaluate(()=>!/prodimg\/t\//.test(document.querySelector('.ps-img img').src)),`المتجر ${n}: صفحة الصنف بالصورة الواضحة`);
  ok(!p.errs.length,`المتجر ${n}: بلا أخطاء ${p.errs}`);await p.context().close()}
 let p=await open({width:390,height:844},{noThumb:1}),s=await first(p);ok(s.w>0&&/prodimg\/[^/]+\?v=/.test(s.src),'المتجر: صورة خفيفة ناقصة ← الأصلية مكانها '+s.src);await p.context().close();
 p=await open({width:390,height:844},{down:1});await p.waitForFunction(()=>R.every((r,i)=>imgU(i)),null,{timeout:15000}).catch(()=>{});s=await first(p);ok(!s.no&&/يتحدّث/.test(s.price)&&!s.usd&&!p.errs.length,'المتجر: السيرفر واقف ← الأصناف بتبين وبلا سعر '+p.errs);await p.context().close();
 // البرنامج: كل صورة واضحة بينعمل إلها نسخة خفيفة بالاسم اللي بيتوقعه المتجر، ومرة وحدة بس
 const o={browser:b},c=await require('./lib').open('l1366','owner',o),put=[];
 await c.ctx.route('**/storage/v1/object/**',r=>{const q=r.request(),u=q.url();if(q.method()==='OPTIONS')return r.fulfill({status:200,headers:{...cors,'access-control-allow-methods':'*'}});if(q.method()==='GET')return r.fulfill({body:JPG,contentType:'image/jpeg',headers:cors});if(u.includes('/list/'))return r.fulfill({json:[{id:'1',name:'old-7.jpg'},{id:null,name:'shared'}],headers:cors});put.push(decodeURIComponent(u.split('/prodimg/')[1]));return r.fulfill({json:{},headers:cors})});
 const n=await c.p.evaluate(async()=>{const k=Object.keys(S.products);S.products={...S.products,[k[0]]:{...S.products[k[0]],hi:7,hip:'old.jpg'},[k[1]]:{...S.products[k[1]],hi:8,hip:'shared/x.jpg'}};const a=await thumbUp([k[0],k[1]]),b=await thumbUp([k[0],k[1]]);return[a,b]});
 ok(n[0]===1&&n[1]===0&&put.join()==='t/shared/x-8.jpg','البرنامج: الصور الخفيفة للمتجر '+JSON.stringify([n,put]));await c.ctx.close();
};
