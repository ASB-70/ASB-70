// محاسبة شركة الثقة: يفتح البرنامج حتى لو انقطع الإنترنت (البيانات نفسها تحتاج اتصالاً)
const C='muhasaba-v3',IMG='muhasaba-img';
self.addEventListener('install',e=>{self.skipWaiting();e.waitUntil(caches.open(C).then(c=>c.addAll(['./','manifest.webmanifest','icon-192.png'])).catch(()=>{}))});
self.addEventListener('activate',e=>{e.waitUntil(caches.keys().then(k=>Promise.all(k.filter(x=>x!==C&&x!==IMG).map(x=>caches.delete(x)))).then(()=>self.clients.claim()))});
self.addEventListener('fetch',e=>{const r=e.request,u=new URL(r.url);
  // clear product photos (files on the server): keep each one on the phone after the first download, so they open at once and are not downloaded again
  if(r.method==='GET'&&u.pathname.includes('/storage/v1/object/public/prodimg/')){e.respondWith(caches.open(IMG).then(c=>c.match(r).then(m=>m||fetch(r).then(res=>{if(res.ok||res.type==='opaque')c.put(r,res.clone());return res}))));return}
  if(r.method!=='GET'||u.origin!==location.origin)return;
  // speed: the page opens at once from the copy saved on the phone, and a fresh copy is saved in the background for next time.
  // the app checks version.txt on start; when there is a new build it reopens with ?v=… and that request always goes to the server.
  if(r.mode==='navigate'&&!u.searchParams.has('v')){const key=u.origin+u.pathname;
    const net=fetch(new Request(r.url,{cache:'no-store'})).then(res=>{if(res.ok){const cp=res.clone();caches.open(C).then(c=>c.put(key,cp))}return res});
    e.respondWith(caches.open(C).then(c=>c.match(key)).then(m=>{if(m){e.waitUntil(net.catch(()=>{}));return m}return net.catch(()=>caches.match('./'))}));return}
  // always ask the server for version.txt (and for the page after an update) so updates arrive at once; fall back to the saved copy when offline
  const fresh=r.mode==='navigate'||u.pathname.endsWith('version.txt');
  e.respondWith(fetch(fresh?new Request(r.url,{cache:'no-store'}):r).then(res=>{if(res.ok&&!u.pathname.endsWith('version.txt')){const cp=res.clone();caches.open(C).then(c=>c.put(fresh?u.origin+u.pathname:r,cp))}return res}).catch(()=>caches.match(r,{ignoreSearch:true}).then(m=>m||caches.match('./'))))});
