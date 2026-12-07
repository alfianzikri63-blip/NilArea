const ROOT=new URL(self.registration.scope);
const PREFIX='nil-pwa:'+ROOT.pathname+':';
const CACHE=PREFIX+'__NIL_CACHE_VERSION__';
const ASSETS=__NIL_ASSET_LIST__;
const URLS=new Set(ASSETS.map(x=>new URL(x,ROOT).href));
const INDEX=new URL('index.html',ROOT).href;
self.addEventListener('install',event=>event.waitUntil((async()=>{
 const cache=await caches.open(CACHE);
 try { await cache.addAll([...URLS].map(url=>new Request(url,{cache:'reload'}))); }
 catch(e){await caches.delete(CACHE);throw e;}
})()));
self.addEventListener('activate',event=>event.waitUntil((async()=>{
 for(const key of await caches.keys())if(key.startsWith(PREFIX)&&key!==CACHE)await caches.delete(key);
 await self.clients.claim();
})()));
self.addEventListener('message',event=>{if(event.data?.type==='NIL_PWA_ACTIVATE')self.skipWaiting();});
self.addEventListener('fetch',event=>{
 const request=event.request,url=new URL(request.url);
 if(request.method!=='GET'||url.origin!==ROOT.origin||!url.pathname.startsWith(ROOT.pathname))return;
 const canonical=url.origin+url.pathname;
 let key=canonical;
 if(request.mode==='navigate'&&(url.pathname===ROOT.pathname||canonical===INDEX))key=INDEX;
 if(!URLS.has(key))return;
 event.respondWith((async()=>{const cache=await caches.open(CACHE);return await cache.match(key)||fetch(request);})());
});
