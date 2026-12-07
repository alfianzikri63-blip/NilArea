import argparse, hashlib, json, re, shutil, zipfile
from pathlib import Path, PurePosixPath

TOOLS=Path(__file__).resolve().parent
parser=argparse.ArgumentParser()
parser.add_argument('--source',type=Path,help='NIL Android ZIP. Default: pilih versionCode tertinggi di root.')
parser.add_argument('--out',type=Path,required=True)
parser.add_argument('--sdk',type=Path,help='Opsional: SDK Supabase UMD lokal.')
a=parser.parse_args()
def inspect(p):
    with zipfile.ZipFile(p) as z:
        names=[n for n in z.namelist() if n=='app/build.gradle' or n.endswith('/app/build.gradle')]
        if len(names)!=1: raise ValueError(f'Struktur Gradle tidak valid: {p.name}')
        n=names[0];g=z.read(n).decode()
        code=int(re.search(r'\bversionCode\s+(\d+)',g).group(1))
        version=re.search(r'\bversionName\s+[\'"]([0-9.]+)[\'"]',g).group(1)
        return code,version,n[:-len('app/build.gradle')]+'app/src/main/assets/web/'
files=[p for p in Path.cwd().iterdir() if p.is_file() and re.fullmatch(r'NIL\d+\.zip',p.name)] if a.source is None else [a.source]
if not files: raise SystemExit('Tidak ada ZIP NIL Android di root.')
source=max(files,key=lambda p:(inspect(p)[0],p.name));code,version,prefix=inspect(source)
out=a.out.resolve();out.mkdir(parents=True,exist_ok=True)
if any(out.iterdir()): raise SystemExit('Folder output harus kosong.')
with zipfile.ZipFile(source) as z:
    for i in z.infolist():
        if not i.filename.startswith(prefix) or i.is_dir():continue
        rel=i.filename[len(prefix):];path=PurePosixPath(rel)
        if path.is_absolute() or '..' in path.parts or '\\' in rel or (i.external_attr>>16)&0o170000==0o120000:raise ValueError('ZIP tidak aman')
        if any(x.startswith('.') for x in path.parts):continue
        if path.name in ('CEK_INSTALL.html','nil455.js','sw.js'):continue
        target=out.joinpath(*path.parts);target.parent.mkdir(parents=True,exist_ok=True);target.write_bytes(z.read(i))
# Fail closed if client key is a secret instead of an explicitly publishable key.
cfg=(out/'supabase-config.js').read_text();key=re.search(r"\bkey\s*:\s*['\"]([^'\"]+)['\"]",cfg)
if not key or not (key.group(1).startswith('sb_publishable_') or key.group(1)=='YOUR_NIL_SUPABASE_PUBLISHABLE_KEY'):raise ValueError('Gunakan Supabase publishable key pada frontend; jangan gunakan secret key.')
for name in ['pwa.js','pwa.css']:shutil.copy2(TOOLS/name,out/name)
html=out/'index.html';s=html.read_text();s=re.sub(r'<title>.*?</title>',f'<title>NIL Area Pro Web {version}</title>',s,count=1)
s=s.replace('</head>',f'<meta name="nil-pwa-version" content="{version}"/><meta name="apple-mobile-web-app-capable" content="yes"/><link rel="stylesheet" href="./pwa.css"/></head>',1)
s,n=re.subn(r'<script\s+src="\./nil455\.js(?:\?[^\"]*)?"\s*></script>','<script src="./pwa.js"></script>',s,count=1)
if n!=1:raise ValueError('Modul updater Android berubah; adapter PWA perlu diperbarui.')
s=s.replace('Unduh APK dari GitHub, lalu instal sebagai pembaruan. Data lokal tetap dipertahankan jika package dan signing key sama.','Versi web baru sudah siap. Simpan laporan yang sedang diedit sebelum memuat ulang.')
s=s.replace('Cek pembaruan dari GitHub Releases.','Cek pembaruan web.').replace('>Download APK</button>','>Terapkan update</button>')
install='''<section class="surface pwa-install-card"><div><h3>NIL Area Web</h3><span id="pwaConnection" class="pwa-connection">Online</span><p id="pwaInstallStatus" role="status">Pasang ke layar utama.</p></div><div class="inline-actions"><button class="btn primary" id="pwaInstall" type="button">Pasang aplikasi</button><button class="btn secondary" id="pwaPersist" type="button">Lindungi penyimpanan</button></div><p>Data perangkat ini terpisah dari APK. Login Cloud atau gunakan backup JSON untuk memindahkan data.</p></section>'''
marker='<section class="surface nil455-update-card" id="nilUpdateCard">'
if marker not in s:raise ValueError('Kartu update tidak ditemukan.')
s=s.replace(marker,install+marker,1)
if a.sdk:
    shutil.copy2(a.sdk,out/'vendor/supabase.js')
    for p in [out/'recovery.html']:
        p.write_text(re.sub(r'https://cdn\.jsdelivr\.net/npm/@supabase/supabase-js@2(?:[^"\s]*)','./vendor/supabase.js',p.read_text()))
    s=re.sub(r'https://cdn\.jsdelivr\.net/npm/@supabase/supabase-js@2(?:[^"\s]*)','./vendor/supabase.js',s)
# Baseline references an XLSX that is absent from the archive. Supply a working CSV alternative.
if not (out/'Template_Import_12_Toko.xlsx').exists() and './Template_Import_12_Toko.xlsx' in s:
    (out/'Template_Import_12_Toko.csv').write_text('KODE TOKO,NAMA TOKO,TARGET QTY,TARGET NS,PLU,BRAND,DESKRIPSI,HPP\n',encoding='utf-8-sig')
    s=s.replace('./Template_Import_12_Toko.xlsx','./Template_Import_12_Toko.csv').replace('↓ Template alternatif','↓ Template CSV alternatif')
html.write_text(s)
# Only one registration, owned by pwa.js.
p=out/'app.js';s=p.read_text();s,n=re.subn(r"if\('serviceWorker'in navigator&&/\^https\?:\$/\.test\(location\.protocol\)&&location\.hostname!==\'appassets\.androidplatform\.net\'\)window\.addEventListener\('load',\(\)=>navigator\.serviceWorker\.register\('\./sw\.js',\{scope:'\./',updateViaCache:'none'\}\)\.catch\(console\.warn\)\);",'',s,count=1)
if n!=1:raise ValueError('Pendaftaran service worker lama berubah; periksa adapter.')
p.write_text(s)
m=out/'manifest.webmanifest';manifest=json.loads(m.read_text());manifest.update(name='NIL Area Pro Web',short_name='NIL Area',start_url='./?source=pwa',id='./',scope='./',display='standalone',theme_color='#14253c',background_color='#f1f4f8');m.write_text(json.dumps(manifest,indent=2,ensure_ascii=False))
(out/'version.json').write_text(json.dumps({'versionName':version,'versionCode':code,'platform':'pwa','baseline':source.name},indent=2))
(out/'.nojekyll').touch()
assets=sorted(p.relative_to(out).as_posix() for p in out.rglob('*') if p.is_file() and not p.name.startswith('.'))
h=hashlib.sha256();
for rel in assets:h.update(rel.encode());h.update((out/rel).read_bytes())
worker=(TOOLS/'sw-template.js').read_text().replace('__NIL_CACHE_VERSION__',str(code)+'-'+h.hexdigest()[:16]).replace('__NIL_ASSET_LIST__',json.dumps(assets))
(out/'sw.js').write_text(worker)
print(f'PWA {version} (build {code}) dari {source.name}, {len(assets)} aset.')
