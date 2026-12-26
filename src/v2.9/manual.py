from pathlib import Path
from zipfile import ZipFile,ZIP_DEFLATED
import hashlib,shutil
w=Path.cwd();out=w/'dist'
em=w.parents[1]/'EliteMotors/v03/package'
z=out/'Gallery30-V2.9-Manual.zip'
def digest(b):return hashlib.sha256(b).hexdigest().upper()
manifest={n:h for h,n in (line.split('  ') for line in (w/'hashes').read_text().splitlines())}
notice=('Gallery 30 v2.9 / Wang\nThe phone render-target lifecycle is adapted from Palmshift v0.1.1 by Piixell (https://github.com/Piixell/Palmshift), GPL-3.0-or-later. Modified for Gallery 30. Source scripts are in the scripts directory. See LICENSE.txt.\n\n'+(em/'NOTICE.txt').read_text('utf-8-sig').split('EliteMotorsBank.asi is')[1])
notice=notice.replace('\n\n a VISE plugin','\n\nEliteMotorsBank.asi is a VISE plugin')
with ZipFile('payload.zip') as ex,ZipFile(z,'w',ZIP_DEFLATED,compresslevel=3) as f:
 assert ex.testzip()==None
 for n in ['安装说明.txt','更新说明.txt']:f.write(out/n,n)
 f.writestr('授权与源码/NOTICE.txt',notice)
 f.write(em/'LICENSE.txt','授权与源码/LICENSE.txt')
 for n in ['Bank.cpp','vise.h','VISE-LICENSE.txt','MIT-joeplenty.txt']:f.write(em/'source'/n,'授权与源码/source/'+n)
 f.write(w/'hashes','游戏文件校验.sha256')
 for n,h in manifest.items():
  b=ex.read(n)
  assert digest(b)==h
  assert n.startswith(('scripts/','plugins/','mods/')) and '.data' not in n
  f.writestr('游戏目录/'+n,b)
 assert ex.read('compat/combined')==(w/'combined/gallery30_play.luau').read_bytes()
with ZipFile(z) as f:
 assert f.testzip()==None
 for n,h in manifest.items():assert digest(f.read('游戏目录/'+n))==h
 g=f.read('游戏目录/scripts/gallery30_play.luau')
 assert b'CLAIM MISS' not in g and b'retain30' not in g and b'STALE CLAIM' not in g and b'require("elite_delivery")' not in g
 print('PASS ZIP',len(f.namelist()),len(manifest),z.stat().st_size)
(out/'SHA256.txt').write_text(''.join(digest(f.read_bytes())+'  '+f.name+'\n' for f in sorted(out.iterdir()) if f.suffix in ['.exe','.zip']),encoding='ascii')
