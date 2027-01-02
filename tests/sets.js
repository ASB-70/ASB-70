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
 /* البيّاع: كل بيعة بتروح مسودة للمدير */
 T.push(async()=>{const db=mk();delete db['meta/products'].data.items[SC];const c=await L.open('m390','sales',{browser:b,db}),p=c.p;await p.evaluate(sc=>{qsSheet();S.qs.wh='main';qsAddK(sc);qsRender()},SC);await p.click('[data-act="qs-go"]');await p.waitForTimeout(1500);const q=db['meta/orders'].data.list;ok(q.length===1&&K.every(k=>q[0].draft.items[0].set&&q[0].draft.items[0].set[k]===1),'البيّاع، طقم بالبيع السريع: وصل للمدير مع قطعه');ok(!p.errs.length,'البيّاع، طقم: بلا أخطاء '+p.errs.join());await c.ctx.close()});
 await Promise.all(T.map(f=>f().catch(e=>ok(false,'sets: '+String(e).slice(0,500)))))};
if(require.main===module)(async()=>{const {chromium}=require('playwright'),b=await chromium.launch();let f=0;await module.exports(b,(c,m)=>{if(!c)f++;console.log((c?'ok   ':'FAIL ')+m)});await b.close();process.exit(f?1:0)})();
