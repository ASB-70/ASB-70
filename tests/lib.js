const {chromium}=require('playwright');const fs=require('fs'),path=require('path');const seed=require('./seed.js');
const ROOT=path.join(__dirname,'..')+'/';const T={js:'text/javascript',html:'text/html; charset=utf-8',css:'text/css',png:'image/png',txt:'text/plain',woff2:'font/woff2',webmanifest:'application/json',json:'application/json'};
const VP={m360:[360,740,1],m390:[390,844,1],m412:[412,915,1],l1366:[1366,768,0],l1536:[1536,864,0],l1093:[1093,614,0],l911:[911,512,0],l1920:[1920,1080,0]};
const now=()=>new Date().toISOString();
const tables={acc_chat:[1,2,3,4,5,6].map(i=>({id:i,room:'saif@thiqa.local',by:i%2?'saif@thiqa.local':'owner@x.y',body:['صباح الخير معلم','أهلين سيف، كيف الشغل؟','اليوم بعنا 14 قطعة، والزبون أبو خالد بدو طقم معالق','ابعتله صورة وسعر النصف جملة','تمام، وبدنا نجيب كراتين من جسر الحج','ماشي'][i-1],txt:'',at:now(),created_at:now(),seen:now()})),
 acc_scout:[1,2,3,4].map(i=>({id:i,title:['طقم معالق 24 قطعة ستانلس','مقلاة غرانيت 28','ساعة حائط خشب','طقم كاسات شاي'][i-1],shop:'محلات المدينة',city:'حلب',day:seed.day(i),price:'145,000 ل.س',usd:9.5,conf:'w',have:['no','low','ok','no'][i-1],note:'عرض جديد عالصفحة',url:'https://example.com',src:'فيسبوك',at:now(),hid:false})),
 acc_scout_shops:[],acc_scout_run:[{at:now(),n:4,note:''}],acc_scout_shot:[],acc_presence:[{email:'saif@thiqa.local',at:now(),chat:false}],acc_backups:[{id:1,created_at:now(),n:900,bytes:5e6}],orders:[],acc_notify:[]};
const t0=u=>u.pathname.replace('/rest/v1/','');
async function open(vp,role,o={}){const [w,h,mob]=VP[vp];const b=o.browser||await chromium.launch();const ctx=await b.newContext({viewport:{width:w,height:h},deviceScaleFactor:o.dsf||1,isMobile:!!mob,hasTouch:!!mob,locale:'ar',timezoneId:'Asia/Damascus',colorScheme:o.dark?'dark':'light',serviceWorkers:'block'});
 const em={owner:'',sales:'saif@thiqa.local',view:'asb70@thiqa.local'}[role];
 await ctx.addInitScript(([em])=>{localStorage.setItem('thiqa-rt','x');localStorage.setItem('thiqa-pr','{"full":0}');/* شاشة الأذان الكاملة بتغطي البرنامج إذا اشتغل الفحص وقت الصلاة */localStorage.setItem('thiqa-email',em||'owner@x.y');if(em){localStorage.setItem('thiqa-spin:'+em,'zz')}},[em]);
 const p=await ctx.newPage();p.errs=[];p.on('pageerror',e=>p.errs.push(String(e).slice(0,200)));
 await ctx.route('**/*',async r=>{const u=new URL(r.request().url()),m=r.request().method();
  if(u.hostname==='asb-70.github.io'){let f=u.pathname.replace(/^\/ASB-70\//,'');if(f.endsWith('/'))f+='index.html';if(f==='muhasaba/index.html'&&o.html)return r.fulfill({body:o.html(fs.readFileSync(ROOT+f,'utf8')),contentType:T.html});const fp=ROOT+f;return fs.existsSync(fp)?r.fulfill({body:fs.readFileSync(fp),contentType:T[f.split('.').pop()]||'application/octet-stream'}):r.fulfill({status:404,body:''})}
  if(u.hostname.endsWith('supabase.co')){const J=(x,s=200)=>r.fulfill({status:s,contentType:'application/json',headers:{'access-control-allow-origin':'*','access-control-allow-headers':'*'},body:JSON.stringify(x)});
   if(m==='OPTIONS')return r.fulfill({status:200,headers:{'access-control-allow-origin':'*','access-control-allow-headers':'*','access-control-allow-methods':'*'}});
   /* ملفات الصور والفيديو: o.files = {bucket/path: {b,t}} */
   if(u.pathname.startsWith('/storage/v1/object/')&&o.files){const c={'access-control-allow-origin':'*','access-control-allow-headers':'*'},k=decodeURIComponent(u.pathname.slice(19)).replace(/^(public|authenticated)\//,'');if(o.net===false)return r.abort();
    if(k.startsWith('list/'))return J([]);if(m==='POST'){if(o.noUp)return J({},500);o.files[k]={b:r.request().postDataBuffer(),t:r.request().headers()['content-type']};return J({Key:k})}const f=o.files[k];return f?r.fulfill({body:f.b,contentType:f.t,headers:c}):r.fulfill({status:400,body:'{}',headers:c})}
   if(t0(u)==='pub_imgs'&&m==='POST'&&o.pub){o.pub.push(...JSON.parse(r.request().postData()));return J([])}
   if(u.pathname.includes('/auth/'))return J({access_token:'a',refresh_token:'x',expires_in:36000});
   const t=u.pathname.replace('/rest/v1/','');if(t!=='acc_docs')return J(tables[t]||[]);
   const q=u.searchParams,DB=o.db||(o.db=JSON.parse(JSON.stringify(seed.docs)));o.log=o.log||[];if(o.net===false)return r.abort();
   const sub=(a,b)=>Array.isArray(b)?Array.isArray(a)&&b.every(x=>a.some(y=>sub(y,x))):b&&typeof b==='object'?!!a&&typeof a==='object'&&Object.keys(b).every(k=>sub(a[k],b[k])):a===b;
   let L=Object.values(DB);for(const [k,v] of q){if(['select','order','limit','offset','on_conflict'].includes(k))continue;const i=v.indexOf('.'),op=v.slice(0,i),x=v.slice(i+1);
     const g=d=>k==='path'?d.path:k==='col'?d.col:k==='updated_at'?d.updated_at:k==='data->>cid'?d.data.cid:k==='data'?d.data:(()=>{throw new Error('filter '+k)})();
     if(op==='eq')L=L.filter(d=>String(g(d))===x);else if(op==='neq')L=L.filter(d=>String(g(d))!==x);else if(op==='gt')L=L.filter(d=>g(d)>x);else if(op==='in'){const S=JSON.parse('['+x.slice(1,-1)+']');L=L.filter(d=>S.includes(g(d)))}else if(op==='cs'){const y=JSON.parse(x);L=L.filter(d=>sub(g(d),y))}else throw new Error('op '+op)}
   const tick=()=>new Date(Date.now()+(o.n=(o.n||0)+1)).toISOString();
   if(m==='POST'){const B=JSON.parse(r.request().postData());o.log.push(B.map(x=>x.path));if(o.onPost)await o.onPost(B,DB);if(o.fail)return J({message:'boom'},400);if(o.locked&&B.some(x=>x.path==='cash/'+o.locked))return J({message:'daylock:'+o.locked},423);if(!/merge-duplicates/.test(r.request().headers().prefer||'')&&B.some(x=>DB[x.path]))return J({message:'duplicate key'},409);const out=B.map(x=>{const d=DB[x.path]={path:x.path,col:x.col,data:x.data,updated_at:tick()};return{path:d.path,updated_at:d.updated_at}});return J(out)}
   if(m==='PATCH'){const B=JSON.parse(r.request().postData());return J(L.map(d=>{d.data=B.data;d.updated_at=tick();return{updated_at:d.updated_at}}))}
   if(m==='DELETE'){for(const d of L)delete DB[d.path];return J(null,200)}
   if(o.onGet)await o.onGet(u,DB,tick);
   if(q.get('order')==='updated_at.desc')L.sort((a,b)=>a.updated_at<b.updated_at?1:-1);else L.sort((a,b)=>a.path<b.path?-1:1);
   const of=+q.get('offset')||0,li=+q.get('limit')||1000;return J(L.slice(of,of+li))}
  return r.abort()});
 const boot=async(q)=>{q.errs=q.errs||[];q.on('pageerror',e=>q.errs.push(String(e).slice(0,300)));await q.goto('https://asb-70.github.io/ASB-70/muhasaba/');await q.waitForFunction(()=>S.loaded&&S.stockLoaded&&S.F&&S.F.roleOK,null,{timeout:20000}).catch(()=>q.errs.push('NOT LOADED'));
  await q.waitForTimeout(700);await q.addStyleTag({content:'#attgate,#ntfgate{display:none!important}'});await q.evaluate(()=>{for(const i of['lock','attgate','ntfgate'])document.getElementById(i).hidden=true;LK.open=true;S.noLock=false;S.bioWait=false});await q.waitForTimeout(o.settle||900);return q};
 await boot(p);await p.evaluate(()=>closeSheet());
 const kill=async(q)=>{try{const c=await ctx.newCDPSession(q);c.send('Page.crash').catch(()=>{});await new Promise(r=>setTimeout(r,300))}catch(e){}await q.close().catch(()=>{});return boot(await ctx.newPage())};
 return{p,ctx,b,boot,kill}}
module.exports={tables,open,VP,seed};
