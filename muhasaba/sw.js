// محاسبة شركة الثقة: يفتح البرنامج حتى لو انقطع الإنترنت (البيانات نفسها تحتاج اتصالاً)
// الشاشة البيضاء: كل الملفات الثابتة (الصفحة، الخطوط، المكتبات، الأيقونات) بتنفتح من الجوال فوراً، وما في شي ثابت بيستنى النت
const C='muhasaba-v3',IMG='muhasaba-img',WAIT=4000;
const CORE=['./','manifest.webmanifest','icon-192.png','icon-512.png','lib/fonts/fonts.css',
  ...['ibm-plex-sans-arabic-arabic-400','ibm-plex-sans-arabic-latin-400','ibm-plex-sans-arabic-arabic-500','ibm-plex-sans-arabic-latin-500','ibm-plex-sans-arabic-arabic-600','ibm-plex-sans-arabic-latin-600',
      'readex-pro-arabic-500','readex-pro-latin-500','readex-pro-arabic-600','readex-pro-latin-600','readex-pro-arabic-700','readex-pro-latin-700'].map(f=>'lib/fonts/'+f+'-normal.woff2')];
// save each file once; a file already on the phone is not downloaded again (saves mobile data)
const keep=(c,u)=>c.match(u).then(m=>m||c.add(u)).catch(()=>{});
self.addEventListener('install',e=>{self.skipWaiting();e.waitUntil(caches.open(C).then(c=>Promise.all(CORE.map(u=>keep(c,u)))).catch(()=>{}))});
self.addEventListener('activate',e=>{e.waitUntil(caches.keys().then(k=>Promise.all(k.filter(x=>x!==C&&x!==IMG).map(x=>caches.delete(x)))).then(()=>self.clients.claim()))});
// a weak link can hang a request for minutes without failing: give up after a few seconds
const late=(p,ms)=>Promise.race([p,new Promise((_,rej)=>setTimeout(()=>rej(new Error('slow')),ms))]);
const bldOf=s=>(/const BUILD='(\d{8}-\d{4})'/.exec(s)||[])[1]||'';
const save=async(key,res)=>{const c=await caches.open(C),cp=res.clone(),nw=bldOf(await res.text()),m=await c.match(key),old=m?bldOf(await m.text()):'';if(nw&&nw>=old)await c.put(key,cp)};
const isPage=u=>u.pathname.endsWith('/')||u.pathname.endsWith('/index.html');
self.addEventListener('fetch',e=>{const r=e.request,u=new URL(r.url);
  // clear product photos (files on the server): keep each one on the phone after the first download, so they open at once and are not downloaded again
  if(r.method==='GET'&&u.pathname.includes('/storage/v1/object/public/prodimg/')){e.respondWith(caches.open(IMG).then(c=>c.match(r).then(m=>m||fetch(r).then(res=>{if(res.ok||res.type==='opaque')c.put(r,res.clone());return res}))));return}
  if(r.method!=='GET'||u.origin!==location.origin)return;
  const key=u.origin+u.pathname;
  // a new build: the app downloads the new page in the background (?v=…) and opens it from this copy.
  // the full address goes to the server, and an older page (the server can return one for a few minutes after a release) never replaces a newer copy
  if(isPage(u)&&u.searchParams.has('v')){e.respondWith(fetch(new Request(r.url,{cache:'no-store',signal:r.signal})).then(res=>{if(res.ok)e.waitUntil(save(key,res.clone()).catch(()=>{}));return res}).catch(()=>caches.match(key).then(m=>m||Response.error())));return}
  // the page opens at once from the copy on the phone, and is downloaded again only when there is a new build
  if(r.mode==='navigate'){e.respondWith(caches.open(C).then(c=>c.match(key)).then(m=>m||fetch(new Request(r.url,{cache:'no-store'})).then(res=>{if(res.ok){const cp=res.clone();caches.open(C).then(c=>c.put(key,cp))}return res}).catch(()=>caches.match('./'))));return}
  // version.txt: always ask the server, but never wait long for it
  if(u.pathname.endsWith('version.txt')){e.respondWith(late(fetch(new Request(r.url,{cache:'no-store'})),WAIT).catch(()=>new Response('',{status:504})));return}
  // fonts, libraries, icons: from the phone first; downloaded once and kept
  const fixed=u.pathname.includes('/lib/')||/\/(icon-\d+\.png|manifest\.webmanifest)$/.test(u.pathname);
  // anything else (e.g. the catalog prices json) must be fresh: server first, the saved copy if the server is slow or unreachable
  if(!fixed){const net=fetch(r).then(res=>{if(res.ok){const cp=res.clone();caches.open(C).then(c=>c.put(r,cp))}return res});
    e.respondWith(late(net,WAIT*2).catch(()=>caches.match(r,{ignoreSearch:true}).then(m=>m||net)));return}
  e.respondWith(caches.open(C).then(c=>c.match(r,{ignoreSearch:true}).then(m=>{if(m)return m;
    const net=fetch(r).then(res=>{if(res.ok){const cp=res.clone();c.put(r,cp)}return res});
    // the font sheet blocks drawing the screen: if it is slow the app opens with the phone's own font, and the real one is saved for next time
    if(u.pathname.endsWith('.css')){e.waitUntil(net.catch(()=>{}));return late(net,WAIT).catch(()=>new Response('',{headers:{'Content-Type':'text/css'}}))}
    return net})))});
