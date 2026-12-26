from pathlib import Path
import hashlib,zipfile,shutil
from build import src,w,sha
p=w.parent/'V280-Phone'
e=w.parents[1]/'EliteMotors/v03/package'
manifest={}
bank='plugins/EliteMotorsBank.asi'
phone='scripts/gallery30_phone.luau'
main='scripts/gallery30_play.luau'
b=(w/'package'/bank).read_bytes()
assert sha(b)=='BBC46CD79ADE782137A9BAA04F2ED523782779672678EB686D8882F97CA7E6C0'
emhash=sha((w/'combined/gallery30_play.luau').read_bytes())
with zipfile.ZipFile(p/'payload.zip') as base,zipfile.ZipFile(w/'payload.zip','w',8,compresslevel=3) as out:
 for l in (src/'files.sha256').read_text(encoding='utf-8-sig').splitlines():
  h,n=l.split('  ')
  data=base.read(n)
  assert h==sha(data),n
  if n in [main,phone]:data=(w/'package'/n).read_bytes()
  out.writestr(n,data)
  manifest[n]=sha(data)
 out.writestr(bank,b)
 manifest[bank]=sha(b)
 out.writestr('compat/combined', (w/'combined/gallery30_play.luau').read_bytes())
 for n in [main,phone]:out.writestr('compat/034/'+n,(e/n).read_bytes())
assert len(manifest)==531
(w/'hashes').write_text(''.join(h+'  '+n+'\n' for n,h in manifest.items()),encoding='ascii')
s=(src/'Setup28.cs').read_text(encoding='utf-8-sig')
def rep(a,b):
 global s
 assert s.count(a)==1,a
 s=s.replace(a,b)
s=s.replace('2.8.0.0','2.9.0.0').replace('V2.8','V2.9').replace('releases/tag/v0.9.8','releases/tag/v0.9.10')
rep('{"scripts/gallery30_phone.luau",new[]{','{"scripts/gallery30_phone.luau",new[]{"51714A65F71E25F1D40A701B83619136DFD4CEFF4ADEA40E2B4DA40AC8A5A4BC","CB5A2F4C16A7DED7AE3066F9E2DC16BBAFE17876569DC81742F99DB1C10FDF31",')
rep('{"scripts/gallery30_play.luau",new[]{','''{"scripts/gallery30_play.luau",new[]{
   "3B84BC1C4ACA1E89E0EADE32A5080D61F1F6E8FB1636A6A4885B4FE53AAFB572",
   "61C726AA72A244DE1F598CCADB58845BCC0F79BBD036A5161271052359D412F5",''')
rep('@"^(scripts/',r'@"^(plugins/EliteMotorsBank\.asi|scripts/')
rep('  var plan=new List<string>();',r'''  const string main="scripts/gallery30_play.luau",phone="scripts/gallery30_phone.luau",bank="plugins/EliteMotorsBank.asi";
  var files=new Dictionary<string,string>(CI);
  string em=Dest(root,"scripts/elite_motors.luau");
  bool elite=File.Exists(em);
  bool revert=elite&&remove;
  bool bankReady=true;
  if(!remove){
    var bundle=File.ReadAllText(Dest(root,"vise-bundle.json"));
    if(Regex.IsMatch(bundle,@"""target_build""\s*:")&&!Regex.IsMatch(bundle,@"""target_build""\s*:\s*""1\.0\.2\.1"""))throw new Exception("仅支持游戏 1.0.2.1。");
    bankReady=Regex.IsMatch(bundle,@"""version""\s*:\s*""0\.9\.[1-9][0-9]+""")&&Regex.IsMatch(bundle,@"""target_build""\s*:\s*""1\.0\.2\.1""");
    if(!bankReady)manifest.Remove(bank);
  }
  if(elite){
    if(HashFile(em)!="B1F9CCB537D7B26273EA9773E9F0BAECEC785BD82CB2DC9EA247776B3065F1F9"||
       !Match(root,"scripts/lib/elite_delivery.luau","6FF98A7E9474DA53B44EFDF4E1FD7CABB0621BDC2D6E2A01C3BD02E0170A3B24")||
       !Match(root,"scripts/lib/elite_catalog.luau","DACFA3D31E0CCA6EE1B80C5885A8E325D5754F0B38AD241BF3B8761827B8787D"))
      throw new Exception("商城版本未知或缺少文件，已停止，未改动商城。请先核对 Elite Motors 0.3.4。");
    if(!bankReady)throw new Exception("商城联动请使用 VISE 0.9.10，游戏 1.0.2.1。");
    if(revert){
      if(!Match(root,main,"COMBO")||!Match(root,phone,manifest[phone]))throw new Exception("未检测到完整的 V2.9 联动版，已保留原文件。");
      Prior[main]=new[]{"COMBO"};
      Prior[phone]=new[]{manifest[phone]};
      manifest.Clear();
      manifest[main]="61C726AA72A244DE1F598CCADB58845BCC0F79BBD036A5161271052359D412F5";
      manifest[phone]="CB5A2F4C16A7DED7AE3066F9E2DC16BBAFE17876569DC81742F99DB1C10FDF31";
      files[main]="compat/034/"+main;files[phone]="compat/034/"+phone;
      remove=false;
    }else{
      Prior[main]=Prior[main].Concat(new[]{manifest[main]}).ToArray();
      manifest[main]="COMBO";
      files[main]="compat/combined";
    }
  }else if(Match(root,main,"61C726AA72A244DE1F598CCADB58845BCC0F79BBD036A5161271052359D412F5")||Match(root,main,"COMBO")){
    throw new Exception("发现商城联动脚本，缺少对应的商城文件，已停止。");
  }
  var plan=new List<string>();'''.replace('COMBO',emhash))
rep(' static void CheckRoot(',''' static bool Match(string root,string rel,string hash){
  string path=Dest(root,rel);return File.Exists(path)&&HashFile(path)==hash;
 }
 static void CheckRoot(''')
rep('var e=z.GetEntry(name);','var e=z.GetEntry(files.ContainsKey(name)?files[name]:name);')
rep('       backups[dest]=File.ReadAllBytes(dest);','''       backups[dest]=File.ReadAllBytes(dest);
       var backup=Dest(root,"Gallery30Backup/v29/"+h+"-"+Path.GetFileName(name)+".bak");
       Directory.CreateDirectory(Path.GetDirectoryName(backup));
       if(!File.Exists(backup))File.Copy(dest,backup,false);
       if(HashFile(backup)!=h)throw new Exception("原文件备份校验失败，请检查 "+backup);''')
rep('  return "已安装 "+plan.Count',r'''  if(revert)return "已恢复商城 0.3.4 对应的展馆脚本，保留商城及其共用提额组件。";
  return (elite?"已保留 ELITE 商城联动。":"")+(bankReady?"已安装活期提额组件。":"本次只安装展馆。活期提额需要 VISE 0.9.10 和游戏 1.0.2.1。")+"\n已安装 "+plan.Count''')
rep('只移除与本版清单一致（含 V2.6 Beta 旧版）的展馆文件，保留馆藏。继续吗？',r'保留馆藏和存档。独立版会移除展馆及提额组件。联动版会退回商城 0.3.4 配套脚本。\n卸载提额前，请先将活期余额降至剧情上限以内。继续吗？')
rep('手机桌面按 Ctrl + G 可直接打开 GALLERY。','含活期提额 · 推荐 VISE 0.9.10   /   手机桌面按 Ctrl + G')
rep('先退出游戏并备份存档，然后选择包含 vodka.exe 的游戏目录。','先退出游戏并备份存档，再选择包含 vodka.exe 的目录。')
rep('  var manifest=new Dictionary<string,string>(CI);','  var manifest=new Dictionary<string,string>(CI);')
rep('  if(remove){\n   foreach(string name','  if(remove && verify)return "仅检查卸载";\n  if(remove){\n   foreach(string name')
(w/'Setup.cs').write_text(s,encoding='utf-8-sig')
print('payload ready',len(manifest))
