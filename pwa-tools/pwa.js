(()=>{
'use strict';
const $=id=>document.getElementById(id),version=document.querySelector('meta[name="nil-pwa-version"]').content;
let registration=null,installPrompt=null,activating=false;
const status=s=>{$('nilUpdateStatus').textContent=s;};
const installStatus=s=>{$('pwaInstallStatus').textContent=s;};
$('nilInstalledVersion').textContent='Versi web: '+version;
$('nilUpdateSettingsDownload').textContent='Terapkan update';
$('nilUpdateDownload').textContent='Muat versi baru';
$('nilUpdateSkip').hidden=true;
const installed=()=>matchMedia('(display-mode: standalone)').matches||navigator.standalone===true;
function updateInstall(){ $('pwaInstall').hidden=installed();installStatus(installed()?'PWA terpasang di perangkat.':'Pasang ke layar utama untuk akses cepat.'); }
function connection(){const el=$('pwaConnection');el.textContent=navigator.onLine?'Online':'Offline';el.dataset.offline=String(!navigator.onLine);}
connection();addEventListener('online',connection);addEventListener('offline',connection);updateInstall();
addEventListener('beforeinstallprompt',e=>{e.preventDefault();installPrompt=e;updateInstall();});
addEventListener('appinstalled',()=>{installPrompt=null;updateInstall();});
$('pwaInstall').onclick=async()=>{if(installPrompt){try{const p=installPrompt;installPrompt=null;await p.prompt();await p.userChoice;updateInstall();}catch{installStatus('Gunakan menu browser untuk memasang.');}}else{installStatus(/iPhone|iPad|iPod/i.test(navigator.userAgent)?'Safari: Bagikan → Tambahkan ke Layar Utama.':'Menu browser (⋮) → Instal aplikasi / Tambahkan ke layar utama.');}};
$('pwaPersist').onclick=async()=>{try{const granted=await navigator.storage?.persist?.();installStatus(granted?'Penyimpanan persisten diizinkan. Tetap buat backup.':'Browser tidak memberikan penyimpanan persisten. Buat backup JSON berkala.');}catch{installStatus('Penyimpanan persisten tidak tersedia.');}};
function available(){if(!registration?.waiting)return;status('Versi web baru siap diterapkan.');$('nilUpdateSettingsDownload').hidden=false;const d=$('nilUpdateDialog');$('nilUpdateVersions').textContent='Versi '+version+' · pembaruan web tersedia';$('nilUpdateChanges').replaceChildren();const li=document.createElement('li');li.textContent='Muat versi terbaru tanpa mengunduh APK.';$('nilUpdateChanges').append(li);if(!d.open)d.showModal();}
function watch(w){if(!w)return;w.addEventListener('statechange',()=>{if(w.state==='installed'&&navigator.serviceWorker.controller)available();});}
async function check(manual=false){if(!registration){if(manual)status('Service worker belum siap. Buka lewat HTTPS.');return;}if(registration.waiting){available();return;}if(manual)status('Memeriksa pembaruan…');try{await registration.update();if(registration.waiting)available();else if(registration.installing){watch(registration.installing);status('Sedang menyiapkan versi web…');}else if(manual)status('Tidak ada pembaruan yang menunggu.');}catch{if(manual)status('Tidak dapat memeriksa pembaruan. Coba saat online.');}}
function apply(){if(!registration?.waiting)return;if(!confirm('Muat versi baru? Pastikan laporan yang sedang diedit sudah disimpan.'))return;activating=true;registration.waiting.postMessage({type:'NIL_PWA_ACTIVATE'});status('Menerapkan pembaruan…');$('nilUpdateDialog').close();}
$('nilCheckUpdate').onclick=()=>check(true);$('nilUpdateDownload').onclick=apply;$('nilUpdateSettingsDownload').onclick=apply;$('nilUpdateLater').onclick=()=>$('nilUpdateDialog').close();
if('serviceWorker'in navigator&&isSecureContext){navigator.serviceWorker.addEventListener('controllerchange',()=>{if(activating)location.reload();});navigator.serviceWorker.register('./sw.js',{scope:'./',updateViaCache:'none'}).then(r=>{registration=r;status('Pembaruan web otomatis aktif.');watch(r.installing);if(r.waiting)available();r.addEventListener('updatefound',()=>watch(r.installing));}).catch(()=>status('Mode offline belum siap. Coba buka kembali saat online.'));let last=Date.now();document.addEventListener('visibilitychange',()=>{if(!document.hidden&&Date.now()-last>60000){last=Date.now();check();}});}else status('PWA memerlukan HTTPS atau localhost.');
})();
