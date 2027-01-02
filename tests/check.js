// فحص تلقائي قبل كل دمج: أرقام النسخة، سلامة الكود، وفتح كل الشاشات للمدير والبيّاع والمشاهد على موبايل ولابتوب بقاعدة بيانات وهمية.
// التشغيل: node tests/check.js   (بدو playwright)
const fs=require('fs'),path=require('path'),vm=require('vm'),{execSync}=require('child_process');
const R=path.join(__dirname,'..')+'/',rd=f=>fs.readFileSync(R+f,'utf8'),bad=[];const ok=(c,m)=>{console.log((c?'ok   ':'FAIL ')+m);if(!c)bad.push(m)};
const h=rd('muhasaba/index.html'),B=(/const BUILD='(\d{8}-\d{4})'/.exec(h)||[])[1],V=rd('muhasaba/version.txt').trim();
ok(B&&B===V,`رقم النسخة نفسه بالبرنامج وبـ version.txt (${B} / ${V})`);
ok(new RegExp('^'+V+' \\| .{10,}','m').test(rd('muhasaba/whatsnew.txt')),'whatsnew.txt فيه سطر لهالنسخة');
if(process.env.BASE_SHA){let old='';try{old=execSync(`git show ${process.env.BASE_SHA}:muhasaba/index.html`,{cwd:R,maxBuffer:5e7}).toString()}catch(e){}const ob=(/const BUILD='(\d{8}-\d{4})'/.exec(old)||[])[1]||'';
  if(old&&old!==h)ok(V>ob,`رقم النسخة أعلى من اللي على main (${ob})`)}
ok(h.trimEnd().endsWith('</html>'),'الملف كامل لآخره');
for(const f of['muhasaba/index.html','admin.html','index.html'])for(const m of rd(f).matchAll(/<script(?![^>]*\bsrc=)(?![^>]*type="(?!text\/javascript|module))[^>]*>([\s\S]*?)<\/script>/g)){try{new vm.Script(m[1])}catch(e){ok(false,f+': '+e.message)}}
for(const f of['muhasaba/sw.js','tax.js'])try{new vm.Script(rd(f))}catch(e){ok(false,f+': '+e.message)}
ok(!/eyJhbGciOi[\w-]{20,}\.[\w-]{40,}|gh[pousr]_[A-Za-z0-9]{30,}|github_pat_\w{30,}|sb_secret_\w{10,}|-----BEGIN (RSA |EC )?PRIVATE KEY/.test(h+rd('admin.html')+rd('index.html')),'ما في مفاتيح سرية بالكود');
(async()=>{const L=require('./lib'),{chromium}=require('playwright'),b=await chromium.launch();
 const VW={owner:['home','customers','due','debts','settings','stock','cash','staff','acc','reports','sales','exp','chat','scout','adv','cont'],view:['home','customers','debts','stock','cash','staff','reports','sales','exp'],sales:['home','customers','stock','cash','sales','chat']};
 const J=[];for(const vp of['m390','l1366'])for(const role of['owner','sales','view'])J.push([vp,role]);
 const work=async()=>{while(J.length){const [vp,role]=J.shift(),T=vp+' '+role;let c;try{const o={browser:b};c=await L.open(vp,role,o);const {p}=c;
   ok(await p.evaluate(()=>window.__up===1&&!document.getElementById('emg')),T+': البرنامج فتح');
   for(const v of VW[role]){const n=await p.evaluate(async v=>{show(v);await new Promise(r=>setTimeout(r,350));const e=document.getElementById('v-'+v);return e&&!e.hidden?e.textContent.trim().length:-1},v);if(n<=0)ok(false,`${T}: شاشة ${v} فاضية أو ما فتحت (${n})`)}
   if(role!=='sales'){const n=await p.evaluate(async()=>{show('detail','c1');for(let i=0;i<40&&!S.ledger;i++)await new Promise(r=>setTimeout(r,100));const n=(S.ledger||[]).length;invView((S.ledger.find(t=>t.inv)||{}).inv);await new Promise(r=>setTimeout(r,700));return $('#scrim').hidden?-n:n});ok(n>0,T+': كشف زبون وفاتورة')}
   if(role==='owner'){const r=await p.evaluate(async()=>{closeSheet();show('detail','c1');for(let i=0;i<40&&!S.ledger;i++)await new Promise(r=>setTimeout(r,100));const k=(S.ledger||[]).length;await addLedgerTx('c1',{id:'zz',k:'pay',a:5,d:today(),n:'تجربة'});const f=await freshDoc('ledgers/c1'),bal=custCache(f.v.tx).balance;return{k,n:f.v.tx.length,same:Math.abs(bal-cust('c1').balance)<.01}});ok(r.n===r.k+1&&r.same,T+': تسجيل دفعة والرصيد مطابق')}
   if(role==='owner'){const r=await p.evaluate(()=>{const w=wkStart(today());return weekCalc({syp:7000,log:[{id:'fp',type:'fpcut',d:w,w,cur:'syp',a:500}]},w).rem.syp});ok(r===6500,T+': حسم البصمة بينزل من الراتب')}
   if(role==='sales'){const r=await p.evaluate(()=>{ordSheet('o0');const a=!!document.querySelector('[data-act="ord-del"]');ordSheet('o2');const b=!!document.querySelector('[data-act="ord-del"]');closeSheet();return{a,b}});ok(!r.a&&r.b,T+': بيحذف مسودته هو بس')}
   {const r=await p.evaluate(async()=>{closeSheet();show('stock');stGo(null);const N=s=>+s.replace(/,/g,''),w=S.wh[1].id;let want=0;for(const k in S.products){const p=S.products[k],q=wq(k,w)-resvAll(k,w);if(!p.off&&p.pack>0&&q>0)want+=Math.floor(q/p.pack+1e-9)}
     const b=document.querySelector(`.ctbr[data-w="${w}"]`),got=N(b.querySelector(':scope>b').textContent),tot=N(document.querySelector('.ctbh .num').textContent),sum=[...document.querySelectorAll('.ctbr>b')].reduce((a,e)=>a+N(e.textContent),0);b.click();await new Promise(r=>setTimeout(r,100));const f=S.stockF.wh,rows=document.querySelectorAll('#slist .ctr').length;stBack();return{want,got,tot,sum,go:f===w&&rows>0,back:S.stockF.wh==='all'&&!S.stockF.o}});
    ok(r.got===r.want&&r.want>0&&r.tot===r.sum&&r.go&&r.back,T+': الطرود الباقية بكل مستودع '+JSON.stringify(r))}
   if(role==='owner'){const r=await p.evaluate(async()=>{const K=Object.keys(S.products).filter(k=>tripAv(k)>0).slice(0,3),old=S.products,P={...old};for(const k of K)P[k]={...P[k],grp:'gt',gname:'طقم تجربة',gkind:'set',unit:'دزينة'};S.products=P;
     const st=setOfG('gt'),sum=r2(K.reduce((a,k)=>a+effP(P[k],'price'),0)),has=()=>plSets(plRows()).find(x=>x[0]===st.code),q=PL.av;PL.q='';PL.sc=null;PL.av=true;const a=has(),u=setUnit(st),w=S.stock[K[1]];S.stock[K[1]]={...w,q:0,w:{main:0}};const b=has();S.stock[K[1]]=w;
     const T=[],f=CanvasRenderingContext2D.prototype.fillText;CanvasRenderingContext2D.prototype.fillText=function(t,...z){T.push(String(t));return f.call(this,t,...z)};const go=async o=>{T.length=0;await drawBulletin({kind:'cust',imgs:false,cur:'usd',tier:'price',sort:'type',...o});return T.includes(pr(sum))&&T.some(t=>t.includes('دزينة من كل')||t==='سعر الطقم')};
     const full=await go({only:new Set(K)}),code=await go({only:new Set(K),sort:'code'}),part=await go({only:new Set(K.slice(1))});CanvasRenderingContext2D.prototype.fillText=f;S.products=old;PL.av=q;return{scr:!!a&&a[1].hw===sum&&u==='دزينة من كل قطعة',out:!b,full,code,part:!part}});ok(Object.values(r).every(Boolean),T+': سعر الطقم بنشرة الأسعار '+JSON.stringify(r))}
   ok(!p.errs.length,T+': بلا أخطاء '+p.errs.slice(0,3).join(' | '))}catch(e){ok(false,T+': '+String(e).slice(0,300))}finally{if(c)await c.ctx.close()}}};
 await Promise.all([work(),work(),work()]);
 await Promise.all([(async()=>{await require('./two')(b,ok);await require('./over')(b,ok);await require('./store')(b,ok)})(),require('./media')(b,ok)]);await require('./sets')(b,ok);await require('./cur')(b,ok);await require('./fx')(b,ok);
 ok(!/xlsx\/0\.18|xlsx\.full\.min/.test(h),'ما في نسخة إكسل قديمة');
 await b.close();console.log(bad.length?`\n${bad.length} FAILED`:'\nALL OK');process.exit(bad.length?1:0)})();
