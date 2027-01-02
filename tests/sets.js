// بيع الطقم لازم ينزّل كل قطعة من المخزون بكل طرق البيع (سام 2027-01-02: المسودة كانت بتضيّع قطع الطقم). بيشتغل من check.js (أو لحاله: node tests/sets.js)
const L=require('./lib'),J=x=>JSON.parse(JSON.stringify(x));
module.exports=async(b,ok)=>{
 const P0=L.seed.docs['meta/products'].data.items,pre=c=>c.slice(0,c.lastIndexOf('-')),G={};for(const k of L.seed.codes)if(k.includes('-'))(G[pre(k)]=G[pre(k)]||[]).push(k);
 const K=Object.values(G).find(a=>a.length>=3).sort((a,z)=>a.localeCompare(z,'en',{numeric:true})).slice(0,3),k9=L.seed.codes.find(k=>!K.includes(k)),SC=pre(K[0])+'-'+K[0].slice(K[0].lastIndexOf('-')+1)+'..'+K[2].slice(K[2].lastIndexOf('-')+1);
 /* المادة الوهمية متل اللي كانت بقاعدة البيانات: كودها كود الطقم وما إلها مجموعة */
 const mk=()=>{const db=J(L.seed.docs),P=db['meta/products'].data.items,T=db['meta/stock'].data.items;for(const k of K){Object.assign(P[k],{grp:'gt',gname:'طقم تجربة',gkind:'set',gprice:30});T[k]={q:80,cost:5,w:{main:50,w2:30}}}
  P[SC]={name:'طقم تجربة',pack:0,unit:'طقم',price:30};db['meta/orders'].data.list=[];for(const f of['stock','products'])db['sx/'+f]={path:'sx/'+f,col:'sx',data:J(db['meta/'+f].data),updated_at:'2026-12-20T00:00:00+00:00'};return db};
 const T=[];
 for(const vp of['m390','l1366'])T.push(async()=>{const db=mk(),o={browser:b,db},c=await L.open(vp,'owner',o),p=c.p,st=w=>K.map(k=>db['meta/stock'].data.items[k].w[w]).join(),t3=n=>[n,n,n].join(),t=m=>vp+' طقم: '+m,ords=()=>db['meta/orders'].data.list,last=()=>Object.values(db).filter(d=>d.col==='invoices').sort((a,z)=>a.updated_at<z.updated_at?1:-1)[0];
  const cust=()=>p.evaluate(async()=>{closeSheet();show('detail','c1');for(let i=0;i<50&&!S.ledger;i++)await new Promise(r=>setTimeout(r,100))}),
   save=f=>p.evaluate(async f=>{S.stockOK=S.simOK=S.dupOK=true;S.limOK='c1|'+invTotal({items:S.draft.items,disc:S.draft.disc});if(f==='inv'){const q=S.draft;const s=S.ledger.find(t=>t.k==='inv'&&Math.abs(t.a-invTotal(q))<.01);S.simOK=s?s.inv:null}await(f==='inv'?saveInvoice():saveOrdDraft())},f).then(()=>p.waitForTimeout(700));
  ok(await p.evaluate(([sc])=>!S.products[sc]&&!!setsAll()[sc],[SC]),t('المادة الوهمية ما بتبيّن، والطقم موجود'));
  /* 1) فاتورة: اختيار الطقم */
  await cust();await p.evaluate(sc=>{invSheet();S.draft.wh='main';pickItem(setLine(setsAll()[sc]),true);S.draft.items[0].qty=2},SC);await save('inv');ok(st('main')===t3(48),t('فاتورة '+st('main')));
  /* تعديل الكمية، مستودع تاني، وبعدها إلغاء */
  await p.evaluate(()=>{invSheet(S.curInv);S.draft.items[0].qty=5});await save('inv');ok(st('main')===t3(45),t('تعديل الفاتورة '+st('main')));
  await p.evaluate(()=>{invSheet(S.curInv);S.draft.items[0].w='w2'});await save('inv');ok(st('main')===t3(50)&&st('w2')===t3(25),t('من مستودع تاني '+st('main')+' / '+st('w2')));
  /* مرتجع طقم واحد */
  await p.evaluate(async()=>{const v=S.curInv;await retCommit(cust('c1'),{groups:[{id:v.id,items:[{i:0,k:retKey(v.items[0]),qty:1}]}],free:[],refund:'debt',wh:'w2',n:'',d:today()})});await p.waitForTimeout(600);ok(st('w2')===t3(26),t('مرتجع '+st('w2')));
  /* 2) مسودة وبعدها فاتورة */
  await cust();await p.evaluate(sc=>{ordDraftOpen('c1');S.draft.wh='main';pickItem(setLine(setsAll()[sc]),true);S.draft.items[0].qty=3},SC);await save('ord');
  const it=ords()[0].draft.items[0];ok(it.set&&K.every(k=>it.set[k]===1)&&await p.evaluate(k=>{const o=S.draft;S.draft={};const r=resv(k,'main');S.draft=o;return r},K[1])===3,t('المسودة حفظت القطع وحجزتها'));
  await p.evaluate(()=>openInvFor('c1','',S.orders[0]));await p.waitForTimeout(700);await save('inv');ok(st('main')===t3(47)&&ords()[0].invNo,t('مسودة صارت فاتورة '+st('main')));
  /* 3) مسودة من نسخة قديمة بلا قطع، باعتماد الكل سوا */
  await p.evaluate(async sc=>{closeSheet();await ordSave([...S.orders,{id:'old1',no:'1999',cid:'c2',cname:cust('c2').name,at:new Date().toISOString(),due:'',note:'',st:'w',draft:{items:[{code:sc,name:'طقم تجربة',pack:50,qty:4,unit:'طقم',price:30}],dest:'حلب',pay:'آجل',wh:'main',disc:0}}]);bulkSheet();await bulkRun()},SC);await p.waitForTimeout(600);
  const v=last().data;ok(st('main')===t3(43)&&v.costTotal===60&&v.noCost===0,t('مسودة قديمة بلا قطع '+st('main')+' كلفة '+v.costTotal));
  /* 4) بيع سريع */
  await p.evaluate(sc=>{document.getElementById('bulkov')?.remove();closeSheet();qsSheet();S.qs.wh='main';qsAddK(sc);S.qs.items[sc]=2;qsRender()},SC);await p.click('[data-act="qs-go"]');await p.waitForTimeout(3000);ok(st('main')===t3(41),t('بيع سريع '+st('main')));
  /* 5) المسح */
  await cust();await p.evaluate(sc=>{invSheet();S.draft.wh='main';tillInv().add(sc,setsAll()[sc],2)},SC);await p.waitForTimeout(500);await save('inv');ok(st('main')===t3(39),t('مسح '+st('main')));
  /* 6) كود مكتوب بالإيد بحرف صغير مع اسم */
  await cust();await p.evaluate(sc=>{invSheet();S.draft.wh='main';S.draft.items=[{code:sc.toLowerCase(),name:'طقم',qty:1,price:30,unit:'طقم',pack:''}]},SC);await save('inv');ok(st('main')===t3(38),t('كود بالإيد '+st('main')));
  /* 7) شيل الطقم من الفاتورة بيرجّع القطع */
  await p.evaluate(async()=>{const v=S.curInv;if(!v)throw new Error('ما في فاتورة');invSheet(v)});await p.evaluate(()=>{S.draft.items.push({code:'',name:'x',fr:1,qty:1,price:1})});await p.evaluate(()=>{S.draft.items.shift()});await save('inv');ok(st('main')===t3(39),t('شيل الطقم من الفاتورة رجّع القطع '+st('main')));
  /* 8) طقم ما عاد موجود: ما بينحفظ */
  const n0=Object.keys(db).length;await cust();await p.evaluate(()=>{invSheet();S.draft.wh='main';S.draft.items=[{code:'ZZ-1..4',name:'طقم قديم',qty:1,price:9}]});await save('inv');ok(Object.keys(db).length===n0,t('كود طقم مجهول: ما انحفظ'));
  /* 9) بلا نت، وبعدها رجع النت */
  await cust();await p.evaluate(sc=>{invSheet();S.draft.wh='main';pickItem(setLine(setsAll()[sc]),true);S.draft.items[0].qty=7},SC);o.net=false;await p.evaluate(()=>{S.stockOK=S.dupOK=true;S.simOK=null;S.limOK='c1|'+invTotal({items:S.draft.items});guard(saveInvoice)});await p.waitForTimeout(2500);const off=st('main');
  /* جهاز تاني باع من نفس القطع بهالوقت */const d=db['meta/stock'],q=d.data.items[K[0]];q.w.main-=1;q.q-=1;d.updated_at=new Date(Date.now()+5000).toISOString();o.net=true;await p.evaluate(()=>window.dispatchEvent(new Event('online')));for(let i=0;i<40&&st('main')===[38,39,39].join();i++)await p.waitForTimeout(500);
  ok(off===t3(39)&&st('main')===[31,32,32].join(),t('بلا نت مع جهاز تاني '+st('main')));
  ok(!Object.values(db['meta/stock'].data.items).some((x,i)=>Object.keys(db['meta/stock'].data.items)[i].includes('..')),t('ما انخلق رصيد لكود الطقم'));
  ok(!p.errs.length,t('بلا أخطاء '+p.errs.join()));await c.ctx.close()});
 /* سعر وكلفة وربح كل قطعة مباعة ضمن طقم (سام 2027-01-02): متل فاتورة 8333، طقمين بـ 6 = 12 وكلفتهن 11.70 */
 const day=new Date(Date.now()-2*864e5).toISOString().slice(0,10);
 for(const vp of['m390','l1366'])T.push(async()=>{const db=mk(),C=[1.25,1.6,3];K.forEach((k,i)=>db['meta/stock'].data.items[k].cost=C[i]);for(const k in db)if(db[k].col==='invoices')delete db[k];
  const set=Object.fromEntries(K.map(k=>[k,1])),inv=(id,no,items,x)=>{const tot=items.reduce((a,i)=>a+i.qty*i.price,0),ct=items.reduce((a,i)=>a+i.qty*i.cost,0);db['invoices/'+id]={path:'invoices/'+id,col:'invoices',data:{id,no,cid:'c1',cname:'زبون الطقم',date:day,createdAt:day+'T1'+no,wh:'main',pay:'آجل',disc:0,items,total:tot,costTotal:ct,noCost:0,profit:tot-ct,...x},updated_at:'2026-12-20T00:00:00+00:00'}},sl=(q,p)=>({code:SC,name:'طقم تجربة',unit:'طقم',qty:q,price:p,cost:5.85,set});
  inv('s1','1',[sl(2,6)]);inv('s2','2',[{code:K[0],name:'لحالها',unit:'دزينة',qty:4,price:1.75,cost:1.25}]);inv('s3','3',[sl(3,7)],{rets:[{id:'r1',date:day,total:7,profit:1.15,items:[sl(1,7)]}]});
  const c=await L.open(vp,'owner',{browser:b,db}),p=c.p,t=m=>vp+' حصة القطعة: '+m;
  const R=await p.evaluate(async([K,SC,day])=>{const z={},near=(a,b,e)=>Math.abs(a-b)<(e||1e-6),sum=(L,f)=>L.reduce((a,x)=>a+f(x),0);
    await loadReports(true);for(let i=0;i<60&&!S.rep.inv;i++)await new Promise(r=>setTimeout(r,100));
    const all=[];for(const k of K){await itemFile(k);all.push(S.itf.L.filter(r=>r.no==='1')[0]);if(k===K[0]){z.html=document.querySelector('#itbox').innerText;z.top=S.itf.L.reduce((a,r)=>a+r.tot,0)}}
    z.rows=all.map(r=>[r.qty,r.tot,r.profit]);z.tot=near(sum(all,r=>r.tot),12);z.pf=near(sum(all,r=>r.profit),.30);z.zero=all.every(r=>r.tot>0&&r.price>0&&r.profit>0);
    z.odd=[1,2,3,7,11].every(q=>[6.01,7,19.99,.05].every(x=>{const it={code:SC,qty:q,price:x,cost:5.85,set:Object.fromEntries(K.map(k=>[k,1]))},M=expMoney([it]);return near(sum(M,m=>m.qty*m.price),r2(q*x))&&near(sum(M,m=>m.qty*m.cost),r2(q*5.85))}));
    const A=anCalc(day,day);z.an=near(sum(A.P,x=>x.rev),A.sales,.005)&&near(sum(A.P,x=>x.pf),A.profit,.005)&&!A.P.some(x=>x.k===SC)&&A.P.length===3;z.anv=[A.sales,A.profit,A.P.map(x=>[x.k,x.q,x.rev,x.pf])];
    const B=cpxBuild((await S.db.collection('invoices').get()).docs).c1;z.cpx=!!B.items[SC]&&K.every(k=>B.items[k].some(x=>x.st===SC&&x.p>0));
    S.cid='c1';S.lpx=null;await lastPxLoad('c1');z.lp=S.lpx.m[K[0]].p===1.75&&!S.lpx.m[K[0]].st&&S.lpx.m[K[1]].st===SC&&S.lpx.m[SC].p===7;
    await tripHist('c1');z.th=S.th.m[K[0]].p===1.75&&S.th.m[K[1]].n===2&&S.th.m[K[1]].p>0;
    const I=await invSold('all',day);z.cnt=K.map(k=>I.m[k]).join()==='9,5,5'&&near(I.val,40);z.cntv=[I.m,I.val];
    const k0=S.stock[K[1]].cost;S.stock[K[1]].cost=0;const W=setPart({[K[0]]:1,[K[1]]:1,[K[2]]:1});z.noc=Object.values(W).every(x=>x>0)&&near(sum(Object.values(W),x=>x),1);S.stock[K[1]].cost=k0;
    return z},[K,SC,day]);
  ok(R.tot&&R.pf&&R.zero,t('ملف الحركة، مجموع القطع = سطر الفاتورة والربح '+JSON.stringify(R.rows)));
  ok(!/0\.00 = /.test(R.html)&&R.html.includes('ضمن طقم'),t('الشاشة ما فيها سعر صفر'));
  ok(R.odd,t('أسعار فيها كسور: المجموع بالسنت'));ok(R.an,t('التحليلات = المبيعات والربح بعد المرتجع '+JSON.stringify(R.anv)));
  ok(R.cpx&&R.lp&&R.th,t('أسعار الزبون وآخر سعر والجولة '+[R.cpx,R.lp,R.th]));ok(R.cnt,t('عمود المباع بالجرد '+JSON.stringify(R.cntv)));ok(R.noc,t('قطعة بلا كلفة: حسب سعر اللائحة'));
  if(process.env.SHOT){await p.evaluate(k=>itemFile(k),K[0]);await p.waitForTimeout(600);await p.screenshot({path:process.env.SHOT+'/'+vp+'.png'})}
  ok(!p.errs.length,t('بلا أخطاء '+p.errs.join()));await c.ctx.close()});
 /* البيّاع: كل بيعة بتروح مسودة للمدير */
 T.push(async()=>{const db=mk();delete db['meta/products'].data.items[SC];const c=await L.open('m390','sales',{browser:b,db}),p=c.p;await p.evaluate(sc=>{qsSheet();S.qs.wh='main';qsAddK(sc);qsRender()},SC);await p.click('[data-act="qs-go"]');await p.waitForTimeout(1500);const q=db['meta/orders'].data.list;ok(q.length===1&&K.every(k=>q[0].draft.items[0].set&&q[0].draft.items[0].set[k]===1),'البيّاع، طقم بالبيع السريع: وصل للمدير مع قطعه');ok(!p.errs.length,'البيّاع، طقم: بلا أخطاء '+p.errs.join());await c.ctx.close()});
 await Promise.all(T.map(f=>f().catch(e=>ok(false,'sets: '+String(e).slice(0,500)))))};
if(require.main===module)(async()=>{const {chromium}=require('playwright'),b=await chromium.launch();let f=0;await module.exports(b,(c,m)=>{if(!c)f++;console.log((c?'ok   ':'FAIL ')+m)});await b.close();process.exit(f?1:0)})();
