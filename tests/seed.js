// بيانات وهمية للتجربة، ما فيها أي زبون أو فاتورة حقيقية (الأصناف من ملفات المتجر العامة)
const fs=require('fs');const R=require('path').join(__dirname,'..')+'/';
const site=JSON.parse(fs.readFileSync(R+'site.json')),imgs=JSON.parse(fs.readFileSync(R+'imgs.json'));
const pad=n=>String(n).padStart(2,'0'),day=k=>{const d=new Date(Date.now()-k*864e5);return d.getFullYear()+'-'+pad(d.getMonth()+1)+'-'+pad(d.getDate())};
let sd=7;const rnd=()=>(sd=(sd*16807)%2147483647)/2147483647,pick=a=>a[Math.floor(rnd()*a.length)],r2=n=>Math.round(n*100)/100;
const rows=site.rows.filter(r=>+r.p>0&&r.c&&imgs[r.i]).slice(0,120);
const items={},stk={},pi={};
rows.forEach((r,i)=>{const p=+r.p;items[r.c]={name:r.d,price:p,pt:r2(p*1.3),unit:r.u||'قطعة',pack:+r.k||12,cat:r.cat,...(i%17===0?{grp:'g'+(i%3)}:{})};delete items[r.c].grp;const a=Math.floor(rnd()*60),b=Math.floor(rnd()*30);stk[r.c]={q:i%9===4?0:a+b,cost:r2(p*.72),w:i%9===4?{}:{main:a,w2:b}};if(imgs[r.i])pi[r.c]='data:image/jpeg;base64,'+imgs[r.i]});
const codes=Object.keys(items);
const N=['محمد الحلبي','مؤسسة النور للأدوات المنزلية','أحمد العلي','أبو خالد منبج','محلات السلام','خالد إبراهيم','شركة الأمل التجارية','عمر الديري','بيت المطبخ العصري','ياسر حمود','محلات الشهباء للمفروشات والأدوات المنزلية','سامر قطيفة','أبو يزن','معرض الفرات','حسن الجاسم','مركز الياسمين','رامي بانياس','عبد الرحمن الشامي','محلات البركة','وليد حمص','زبون نقدي'];
const C=['حلب','دمشق','حمص','منبج','حماة','بانياس','قطيفة','الرقة'];
const docs={},put=(p,d)=>docs[p]={path:p,col:p.slice(0,p.lastIndexOf('/')),data:d,updated_at:'2026-12-20T00:00:00+00:00'};
const inv=[];let no=1200;
N.forEach((n,i)=>{const id='c'+i,tx=[];const k=2+Math.floor(rnd()*4);for(let j=0;j<k;j++){const d=day(Math.floor(rnd()*80)),its=[];const m=2+Math.floor(rnd()*7);for(let q=0;q<m;q++){const c=pick(codes),p=items[c];its.push({code:c,name:p.name,qty:1+Math.floor(rnd()*24),unit:p.unit,pack:p.pack,price:p.price,cost:stk[c].cost})}
 const tot=r2(its.reduce((s,x)=>s+x.qty*x.price,0)),co=r2(its.reduce((s,x)=>s+x.qty*x.cost,0)),iid='i'+(++no);const v={no:String(no),cid:id,cname:n,date:d,items:its,total:tot,costTotal:co,profit:r2(tot-co),pay:j%3?'آجل':'نقدي',at:d+'T10:00:00Z',dest:C[i%8],shipper:'شركة مسارات للشحن',wh:'main'};put('invoices/'+iid,v);tx.push({id:'t'+iid,k:'inv',d,a:tot,no:String(no),inv:iid,n:'فاتورة '+no});if(rnd()>.4||i%5===0)tx.push({id:'p'+iid,k:'pay',d:day(Math.floor(rnd()*20)),a:i%5===0?tot:r2(tot*.5),n:'دفعة كاش'})}
 if(i===6)tx.push({id:'px',k:'pay',d:day(2),a:5200,n:'دفعة مقدمة'});
 const bal=r2(tx.reduce((s,t)=>s+(t.k==='inv'?t.a:-t.a),0));put('ledgers/'+id,{tx});put('customers/'+id,{name:n,city:C[i%8],phone:'09440000'+pad(i),balance:bal,age:bal>0?20+i:0,lastPay:day(3+i),...(i%6===1?{dueAt:day(1)}:{}),...(i===20?{walkin:true}:{})})});
put('settings/main',{company:'شركة الثقة لاستيراد الأدوات المنزلية',rate:152,rtMan:day(0),lastBackup:day(1)});
put('settings/fxauto',{rate:152,at:new Date().toISOString(),src:'LiraScope'});
put('meta/products',{items});put('meta/stock',{items:stk,wh:[{id:'main',name:'محل النعيمي'},{id:'w2',name:'جسر الحج'}]});
put('meta/orders',{list:[0,1,2,3,4].map(i=>({id:'o'+i,no:String(1300+i),cid:'c'+i,cname:N[i],at:new Date(Date.now()-i*8e7).toISOString(),due:day(-2),st:'w',note:i%2?'مع أبو أحمد':'',...(i===2?{by:'saif@thiqa.local',byName:'سيف'}:{}),draft:{items:codes.slice(i*4,i*4+5).map(c=>({code:c,name:items[c].name,qty:12,unit:items[c].unit,pack:items[c].pack,price:items[c].price})),dest:C[i],pay:'آجل',wh:'main',disc:0}}))});
const mk=(i,dir,cur,a,n,x)=>({id:'x'+i,t:new Date(Date.now()-i*2e6).toISOString(),dir,cur,a,n,...x});
for(let k=0;k<25;k++)put('cash/'+day(k),{date:day(k),rate:152,open:{usd:1840,syp:965000},closed:k?{usd:1840,syp:965000}:null,tx:[mk(1,'in','usd',320,'دفعة محمد الحلبي'),mk(2,'in','syp',145000,'مبيع نقدي'),mk(3,'out','syp',38000,'محروقات للسيارة',{cat:'fuel'}),mk(4,'out','usd',25,'أجور تحميل',{cat:'ship'}),mk(5,'in','syp',76000,'مبيع نقدي'),mk(6,'out','syp',22000,'ضيافة',{cat:'hosp'})]});
['سيف الدين','محمود السائق','نور','أبو حسن'].forEach((n,i)=>put('staff/s'+i,{name:n,role:i===1?'سائق':'موظف',usd:60+i*10,syp:0,start:'202'+(1+i)+'-03-01',log:[{id:'l'+i,type:'draw',d:day(1),cur:'usd',a:10},{id:'m'+i,type:'ot',d:day(2),cur:'usd',a:5,h:3}]}));
put('fin/main',{cats:[]});
put('roles/saif@thiqa.local',{role:'sales',name:'سيف'});put('roles/asb70@thiqa.local',{role:'view',name:'المؤسس'});
put('pimg/a',{list:[]});
{const s=docs['meta/stock'].data;put('sx/stock',{...s,items:Object.fromEntries(Object.entries(s.items).map(([k,{q,w}])=>[k,{q,w}]))})}
put('sx/customers',{list:N.map((n,i)=>({id:'c'+i,name:n,city:C[i%8],phone:'09440000'+pad(i)}))});
const img=Object.entries(pi);for(let i=0;i<img.length;i+=40)put('pimg/p'+i/40,{list:img.slice(i,i+40).map(([k,d])=>({c:k,d}))});
module.exports={docs,codes,imgs,day,N};
