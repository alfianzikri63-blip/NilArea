import argparse, os, re, hashlib
from pathlib import Path
p=argparse.ArgumentParser();p.add_argument('--source',type=Path,required=True);p.add_argument('--java',type=Path);p.add_argument('--refresh-cache',action='store_true');a=p.parse_args()
repo=os.environ.get('GITHUB_REPOSITORY','')
if repo and not re.fullmatch(r'[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+',repo):raise SystemExit('Invalid repository')
if repo and repo.lower().endswith('/rpmarea'):raise SystemExit('Use a separate NIL repository')
url=os.environ.get('NIL_SUPABASE_URL','');key=os.environ.get('NIL_SUPABASE_PUBLISHABLE_KEY','')
if url or key:
    if not re.fullmatch(r'https://[a-z0-9-]+\.supabase\.co',url) or not re.fullmatch(r'sb_publishable_[A-Za-z0-9_-]+',key):raise SystemExit('Invalid NIL Supabase URL or publishable key')
    if url != 'https://nicorzhqjdpodpjplwjw.supabase.co':raise SystemExit('Only the designated NIL project is allowed')
    (a.source/'supabase-config.js').write_text(f"window.NIL_AREA_SUPABASE = {{url: '{url}', key: '{key}', workspaceId: 'nil-area-12'}};\n")
if repo:
    for f in [a.source/'nil455.js',a.java]:
        if f and f.exists():f.write_text(f.read_text().replace('github.com/OWNER/NILArea/',f'github.com/{repo}/'))
if a.refresh_cache:
    sw=a.source/'sw.js';s=sw.read_text();digest=hashlib.sha256((a.source/'supabase-config.js').read_bytes()).hexdigest()[:12];s=re.sub(r"(const CACHE\s*=\s*PREFIX\s*\+\s*['\"])([^'\"]+)",lambda m:m[1]+m[2]+'-'+digest,s,count=1);sw.write_text(s)
