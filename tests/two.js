// جهازين سوا، والفواتير القديمة، والمقبوض الغريب بالليرة. بيشتغل من check.js (أو لحاله: node tests/two.js)
const L=require('./lib'),J=x=>JSON.parse(JSON.stringify(x));
module.exports=async(b,ok)=>{
 const led=async(p,id)=>p.evaluate(async id=>{show('detail',id);for(let i=0;i<50&&!S.ledger;i++)await new Promise(r=>setTimeout(r,100))},id);
 const oldDb=()=>{const db=J(L.seed.docs);db['meta/stock'].data.stkStart=L.seed.day(5);const iv=Object.values(db).find(d=>d.col==='invoices'&&d.data.date<L.seed.day(20)&&d.data.cid!=='c20'&&d.data.pay==='آجل'&&new Set(d.data.items.map(x=>x.code)).size===d.data.items.length);iv.data.stk=true;return{db,id:iv.path.slice(9),cid:iv.data.cid}};
 const T=[
 async()=>{for(const how of['edit','void']){const {db,id,cid}=oldDb(),c=await L.open('m390','owner',{browser:b,db}),p=c.p,q0=JSON.stringify(db['meta/stock'].data.items);await led(p,cid);
   await p.evaluate(async([id,how])=>{S.curInv={id,...(await S.db.doc('invoices/'+id).get()).data()};if(how==='void')return invVoid('تجربة');invSheet(S.curInv);S.draft.note='x';S.simOK=true;await saveInvoice()},[id,how]);await p.waitForTimeout(1200);
   const v=db['invoices/'+id].data;ok((how==='void'?!!v.void:v.note==='x')&&JSON.stringify(db['meta/stock'].data.items)===q0,'فاتورة قبل الجرد ('+how+'): المخزون ما تغيّر');await c.ctx.close()}},
 async()=>{const db=J(L.seed.docs);{const s=db['meta/stock'].data.items[L.seed.codes[0]];s.w={main:500};s.q=500}const c=await L.open('l1366','owner',{browser:b,db}),p=c.p;await led(p,'c1');
   const mk=(usd,syp,tot=222)=>p.evaluate(async([usd,syp,tot])=>{invSheet();const k=Object.keys(S.products)[0],q0=wq(k,'main');Object.assign(S.draft,{wh:'main',pay:'نقدي',cashCur:'mix',cashRate:String(curRate()),items:[{code:k,name:S.products[k].name,qty:'10',price:String(tot/10),pack:12,unit:'قطعة'}]});const d=S.draft;d.cashUsd=String(usd);d.cashSyp=String(syp||Math.round((tot-usd)*curRate()));syncCash(d,'syp');renderInv();const w=!!$('#cashodd');S.simOK=true;await saveInvoice();const first=!!d.id;if(!first)await saveInvoice();await new Promise(r=>setTimeout(r,900));return{w,first,saved:!!d.id,dq:q0-wq(k,'main')}},[usd,syp,tot]);
   const a=await mk(130,450),n=await mk(130,0,240);ok(a.w&&!a.first&&a.saved&&a.dq===10,'مقبوض بالليرة غريب: تنبيه وتأكيد '+JSON.stringify(a));ok(!n.w&&n.first&&n.dq===10,'مقبوض بالليرة طبيعي: بلا تنبيه، والبضاعة نزلت '+JSON.stringify(n));
   const e=await p.evaluate(async()=>{await quickSale();await new Promise(r=>setTimeout(r,800));const ev=new Event('keydown',{bubbles:true});window.dispatchEvent(ev);document.dispatchEvent(ev);return 1});ok(!p.errs.length,'حدث كيبورد بلا زر: بلا أخطاء '+p.errs.join());await c.ctx.close()},
 async()=>{const db=J(L.seed.docs);db['meta/stocklog']={path:'meta/stocklog',col:'meta',data:{list:[]},updated_at:'2026-12-20T00:00:00+00:00'};
   const [A,B]=await Promise.all([L.open('l1366','owner',{browser:b,db}),L.open('m390','owner',{browser:b,db})]),k=L.seed.codes[0],D=await A.p.evaluate(()=>today());
   const both=(f,x,y)=>Promise.all([A.p.evaluate(f,x),B.p.evaluate(f,y)]);
   const n0=db['ledgers/c1'].data.tx.length,q0=db['meta/stock'].data.items[k].q,c0=((db['cash/'+D]||{data:{tx:[]}}).data.tx).length;
   for(let i=0;i<3;i++)await both(id=>addLedgerTx('c1',{id,k:'pay',a:5,d:today(),n:id}),'zA'+i,'zB'+i);
   await both(([k,d])=>{const st={...S.stock};addW(st,k,'main',d);return saveStock(st)},[k,100],[k,7]);
   await both(([k,d])=>addLog([{t:new Date(Date.now()+d).toISOString(),code:k,kind:'in',d,q:d,w:'main'}]),[k,100],[k,7]);
   await both(id=>cashAdd(today(),{id,t:new Date().toISOString(),dir:'in',cur:'usd',a:3,n:id}),'kA','kB');
   await both(async a=>{show('cash');for(let i=0;i<50&&!S.cash;i++)await new Promise(r=>setTimeout(r,100))},0,0);
   await both(async a=>{$('#cqa').value=String(a);quickCash('in','usd');await S.flushP},11,12);
   await A.p.waitForTimeout(5000);const t=db['ledgers/c1'].data.tx,bal=await A.p.evaluate(t=>custCache(t).balance,t);
   ok(t.length===n0+6&&Math.abs(bal-db['customers/c1'].data.balance)<.01,`دفعات من جهازين بنفس اللحظة: كلها انحفظت والرصيد مطابق (${t.length-n0}/6، ${bal} / ${db['customers/c1'].data.balance})`);
   ok(db['meta/stock'].data.items[k].q===q0+107,`بضاعة من جهازين بنفس اللحظة (${db['meta/stock'].data.items[k].q-q0}/107)`);
   ok(db['meta/stocklog'].data.list.length===2,'سجل المخزون من جهازين ('+db['meta/stocklog'].data.list.length+'/2)');
   const ct=db['cash/'+D].data.tx;ok(ct.length===c0+4&&new Set(ct.map(x=>x.id)).size===ct.length,`الصندوق من جهازين (${ct.length-c0}/4)`);
   ok(!Object.keys(db).some(x=>x.startsWith('conflicts/')),'بلا تعارضات');ok(!A.p.errs.length&&!B.p.errs.length,'جهازين: بلا أخطاء '+[...A.p.errs,...B.p.errs].join());await A.ctx.close();await B.ctx.close()},
 /* المورد والموظف ورقم السند من جهازين */
 async()=>{const db=J(L.seed.docs),put=(p,data)=>db[p]={path:p,col:p.slice(0,p.lastIndexOf('/')),data,updated_at:'2026-12-20T00:00:00+00:00'};put('suppliers/m1',{name:'مورد',balance:1000});put('sledgers/m1',{tx:[{id:'p0',k:'pur',a:1000,d:L.seed.day(9),ref:'1'}]});put('fin/main',{cats:[],seq:{p:7}});
   const [A,B]=await Promise.all([L.open('l1366','owner',{browser:b,db}),L.open('m390','owner',{browser:b,db})]),both=(f,x,y)=>Promise.all([A.p.evaluate(f,x),B.p.evaluate(f,y)]);
   await both(async()=>{await finLoad(true);staffSub();for(let i=0;i<50&&!S.staffLoaded;i++)await new Promise(r=>setTimeout(r,100));show('emp','s0')},0,0);
   /* شاشة الدفعة نفسها: من الصندوق */
   const pay=async a=>{S.F.sid='m1';await sledGet('m1');spaySheet('pay');$('#sp-a').value=String(a);await saveSpay();closeSheet()};for(let i=0;i<3;i++)await both(pay,10,7);
   await both(async a=>{S.lf={type:'draw',cur:'usd',a:'',n:'',cashout:'false'};await stfPut('s0',v=>({log:[...v.log,{id:'q'+a,type:'draw',d:today(),cur:'usd',a}]}))},3,4);
   /* نسخة قديمة عالشاشة: حركة جهاز ما بتمسح حركة التاني */
   const n1=db['staff/s0'].data.log.length;await A.p.evaluate(()=>{const e=emp('s0');e.log=e.log.slice(0,1)});await A.p.evaluate(async()=>{S.eid='s0';paySheet();$('#pay-u').value='5';$('#pay-cash').checked=false;await savePay()});
   await A.p.waitForTimeout(5500);const t=db['sledgers/m1'].data.tx,no=t.filter(x=>x.k==='pay').map(x=>x.pno);
   ok(t.length===7&&Math.abs(db['suppliers/m1'].data.balance-949)<.01,`دفعات مورد من جهازين بنفس اللحظة: كلها انحفظت والرصيد مطابق (${t.length-1}/6، ${db['suppliers/m1'].data.balance}/949)`);
   ok(new Set(no).size===6&&db['fin/main'].data.seq.p===13,'سندات الصرف: كل سند برقم لحالو '+no.join());
   ok(n1===4&&db['staff/s0'].data.log.length===5,`سجل الموظف من جهازين (${n1}/4، ${db['staff/s0'].data.log.length}/5)`);
   /* إلغاء نفس الدفعة من الجهازين */const id=t[1].id;await both(async id=>{S.F.sid='m1';await sledGet('m1');S.F.sto=S.F.sled.m1.find(x=>x.id===id);await stxVoid('غلط')},id,id);await A.p.waitForTimeout(5000);
   ok(!!db['sledgers/m1'].data.tx.find(x=>x.id===id).void&&Math.abs(db['suppliers/m1'].data.balance-949-t[1].a)<.01,'إلغاء دفعة مورد من الجهازين: مرة وحدة '+db['suppliers/m1'].data.balance);
   ok(!Object.keys(db).some(x=>x.startsWith('conflicts/')),'المورد: بلا تعارضات '+JSON.stringify(Object.values(db).filter(x=>x.col==='conflicts').map(x=>[x.data.path,x.data.lost])));ok(!A.p.errs.length&&!B.p.errs.length,'المورد: بلا أخطاء '+[...A.p.errs,...B.p.errs].join());await A.ctx.close();await B.ctx.close()},
 async()=>{const c=await L.open('l1366','owner',{browser:b}),p=c.p;let good='r1',n=1,rej=0;
   await c.ctx.route('**/auth/v1/token*',r=>{const t=JSON.parse(r.request().postData()||'{}').refresh_token,h={'access-control-allow-origin':'*'};if(t!==good){rej++;return r.fulfill({status:400,headers:h,contentType:'application/json',body:JSON.stringify({msg:'Invalid Refresh Token: Already Used'})})}good='r'+(++n);return r.fulfill({status:200,headers:h,contentType:'application/json',body:JSON.stringify({access_token:'a',refresh_token:good,expires_in:-1})})});
   const r=await p.evaluate(async()=>{const mk=()=>makeSbDb();LS.set('thiqa-rt','r1');const w1=mk(),w2=mk(),o=[];for(const w of[w1,w2,w1,w2])o.push(await w.doc('meta/stock').get().then(s=>s.exists,e=>e.message));return o}).catch(e=>[String(e)]);ok(r.every(x=>x===true),'شباكين بنفس الدخول: التنين شغّالين '+JSON.stringify(r)+' رفض '+rej);await c.ctx.close()}];
 await Promise.all(T.map(f=>f().catch(e=>ok(false,'two: '+String(e).slice(0,300)))))};
if(require.main===module)(async()=>{const {chromium}=require('playwright'),b=await chromium.launch();let f=0;await module.exports(b,(c,m)=>{if(!c)f++;console.log((c?'ok   ':'FAIL ')+m)});await b.close();process.exit(f?1:0)})();
