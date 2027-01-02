// سعر الصرف لما يوقف المصدر: دالة السيرفر acc-fx-rate (بساعة ومواقع وهمية) + البرنامج. بيشتغل من check.js (أو لحاله: node tests/fx.js)
const fs=require('fs'),path=require('path'),vm=require('vm'),L=require('./lib'),J=x=>JSON.parse(JSON.stringify(x));
const SRC=require('module').stripTypeScriptTypes(fs.readFileSync(path.join(__dirname,'../muhasaba/supabase/functions/acc-fx-rate/index.ts'),'utf8'));
module.exports=async(b,ok)=>{
 const H=36e5,t0=Date.parse('2027-01-02T17:30:00Z');let now=t0,doc,w,lira,sp,nt,lc,sc,h;
 class D extends Date{constructor(...a){super(...(a.length?a:[now]))}static now(){return now}}
 const R=(s,j)=>({ok:s<400,status:s,json:async()=>j,text:async()=>''});
 const ctx=vm.createContext({Date:D,AbortSignal:{timeout:()=>0},encodeURIComponent,Response:class{constructor(x){this.x=JSON.parse(x)}},Deno:{env:{get:k=>k==='SUPABASE_URL'?'http://db':'k'},serve:f=>{h=f}},
  fetch:async(u,o)=>{if(u.includes('lirascope')){lc++;return typeof lira==='number'&&lira>=400?R(lira):R(200,{marketRates:[{currency:'USD',sell:lira,buy:lira-1,timestampUtc:new D().toISOString()}]})}
   if(u.includes('sp-today')){sc++;return typeof sp==='number'&&sp<1000?R(sp):R(200,{data:{currencies:[{code:'USD',updated_at:new D().toISOString(),cities:{damascus:{sell:sp,buy:sp-100}}}]}})}
   if(u.includes('/rpc/')){nt.push(JSON.parse(o.body).p_new);return R(200)}if(o.method==='POST'){doc=JSON.parse(o.body).data;w++;return R(201)}return R(200,[{data:J(doc)}])}});
 vm.runInContext(SRC,ctx);const mins=async n=>{for(let i=0;i<n;i++){await h();now+=6e4}};
 const reset=()=>{w=0;nt=[];lc=sc=0};reset();
 // نفس حالة 2/1/2027: LiraScope 401 والسعر واقف على 143
 doc={at:'2027-01-02T16:45:00Z',ok:false,sp:{v:143,at:'2026-12-29T20:59:03+03:00',got:'2026-12-29T21:00:00Z'},buy:142,spN:0,kind:'err',lira:{b:142,v:143,at:'2026-12-29T14:04:29Z'},ntfV:143,rate:143,spDay:'2027-01-02',rateAt:'2026-12-29T23:33:00Z'};
 lira=401;sp=14250;await mins(30);ok(doc.kind==='ok'&&doc.src==='sp'&&doc.rate===142.5&&doc.buy===141.5&&sc===1&&lc===1&&nt.join()==='142.5'&&w<=3,'السعر: LiraScope واقف ← «الليرة اليوم» مكانه بطلب واحد '+JSON.stringify([doc.kind,doc.src,doc.rate,sc,lc,nt,w]));
 reset();await mins(48*60);ok(sc===6&&lc<=49&&w<250&&doc.kind==='ok',`السعر: يومين كاملين = ${sc} طلبات «الليرة اليوم» و${lc} لـ LiraScope، ${w} كتابة`);
 reset();sp=500;await mins(24*60);ok(doc.kind==='err'&&doc.rate===142.5&&now-Date.parse(doc.rateAt)>6*H&&sc===3&&!nt.length,'السعر: المصدرين واقفين ← آخر سعر بيضل '+JSON.stringify([doc.kind,doc.rate,doc.rateAt,sc]));
 reset();lira=144;await mins(61);ok(doc.kind==='ok'&&doc.src==='lira'&&doc.rate===144&&nt.join()==='144','السعر: رجع LiraScope ← رجعنا عليه '+JSON.stringify([doc.src,doc.rate,nt]));
 // البرنامج
 const ago=d=>new Date(Date.now()-d*864e5).toISOString(),db=J(L.seed.docs),c=await L.open('m390','owner',{browser:b,db}),p=c.p;
 const r=await p.evaluate(async([d4,d1,h1])=>{const s0=S.settings,f0=S.arDoc,o={},T=(st,F)=>{S.settings={...s0,rtMan:'',rtAuto:true,rate:140,...st};S.arDoc=F;return curRate()},err={kind:'err',src:'lira',rate:143,buy:142,rateAt:d4,lira:{v:143,at:d4},note:'واقف'};
   o.keep=T({rtSrc:'auto',rtAt:d4},err)===143;o.man=T({rtSrc:'manual',rtAt:d1,rate:150},err)===150;o.back=T({rtSrc:'manual',rtAt:d1,rate:150},{...err,kind:'ok',src:'sp',rate:142.5,rateAt:h1})===142.5;o.today=T({rtSrc:'manual',rtAt:d1,rtMan:today(),rate:150},{...err,kind:'ok',rateAt:h1})===150;o.off=T({rtAuto:false,rate:150},{...err,kind:'ok',rateAt:h1})===150;
   o.lbl=/الليرة اليوم/.test((S.arDoc={...err,kind:'ok',src:'sp',rateAt:h1},S.settings.rtAuto=true,S.settings.rtSrc='auto',plRateTxt(142)))&&/آخر سعر وصل \d\d\/\d\d/.test((S.arDoc=err,plRateTxt(143)));
   // نفس السعر بالإيد
   S.view='cash';S.cday=today();S.settings={...s0,rtMan:'',rtAuto:true,rtSrc:'auto',rtAt:d4,rate:143};S.cash={...(S.cash||{}),rate:143};const sv=async(t,F)=>{S.arDoc=F;S.settings={...S.settings,rtMan:'',rtSrc:'auto',rtAt:d4};rateSheet();const i=$('#r-rate');if(t){i.value='143';i.dispatchEvent(new Event('input',{bubbles:true}))}$('#rateform').requestSubmit();for(let k=0;k<30&&!$('#scrim').hidden;k++)await new Promise(r=>setTimeout(r,100));return S.settings.rtMan===today()&&S.settings.rtSrc==='manual'};
   const live={...err,kind:'ok',rateAt:h1};o.same=await sv(true,live);o.plain=!(await sv(false,live));o.stop=await sv(false,err);return o},[ago(4),ago(1),ago(.02)]);
 ok(Object.values(r).every(Boolean),'البرنامج: آخر سعر، اليدوي الأحدث، ونفس السعر بالإيد '+JSON.stringify(r));ok(!p.errs.length,'سعر الصرف: بلا أخطاء '+p.errs.join());await c.ctx.close()};
if(require.main===module)(async()=>{const b=await require('playwright').chromium.launch();let f=0;await module.exports(b,(c,m)=>{console.log((c?'ok   ':'FAIL ')+m);if(!c)f=1});await b.close();process.exit(f)})();
