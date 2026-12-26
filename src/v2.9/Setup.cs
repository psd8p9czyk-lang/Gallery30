using System;
using System.IO;
using System.IO.Compression;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Security.Cryptography;
using System.Windows.Forms;
using System.Reflection;

[assembly:AssemblyTitle("Gallery 30 · 共用版安装器")]
[assembly:AssemblyVersion("2.9.0.0")]
class Setup : Form {
 const string Vise="https://github.com/letilav0/VISE/releases/tag/v0.9.10";
 const string TitleText="Gallery 30   /   V2.9 共用版";
 static readonly StringComparer CI=StringComparer.OrdinalIgnoreCase;
 // Older gallery30_play.luau builds we recognise: the V2.6 Beta release, and the unpublished hotfix16
 // dev build that our live test D:\Vodka used. For both, every other manifest file is unchanged, so
 // the V2.7 installer may upgrade in place and the uninstaller may remove the old play script too.
 static readonly Dictionary<string,string[]> Prior=new Dictionary<string,string[]>(CI){
  {"scripts/gallery30_phone.luau",new[]{"51714A65F71E25F1D40A701B83619136DFD4CEFF4ADEA40E2B4DA40AC8A5A4BC","CB5A2F4C16A7DED7AE3066F9E2DC16BBAFE17876569DC81742F99DB1C10FDF31","8869CAD904C7EC61166EF8D77F64D6FC54E0AE3CD2F61B0870B9C9DE66D976B1"}},
  {"scripts/gallery30_play.luau",new[]{
   "3B84BC1C4ACA1E89E0EADE32A5080D61F1F6E8FB1636A6A4885B4FE53AAFB572",
   "61C726AA72A244DE1F598CCADB58845BCC0F79BBD036A5161271052359D412F5",
   "F4B03D41A8BCD04137663205758815548CD60312F922BED17BDE6A8406458338",
   "08E6A660B599F3AF2B739D36761F16352495C6AB452D453DC9AFD5D76726AFDD"
  }}
 };
 static bool IsPrior(string key,string hash){string[] prior;return Prior.TryGetValue(key,out prior)&&Array.IndexOf(prior,hash)>=0;}
 static string Hash(Stream input){
  using(var sha=SHA256.Create())return BitConverter.ToString(sha.ComputeHash(input)).Replace("-","");
 }
 static string HashFile(string file){using(var r=File.OpenRead(file))return Hash(r);}
 static string Dest(string root,string rel){
  if(rel.Contains("..")||rel.Contains(":")||rel.Contains("\\")||rel.StartsWith("/")||rel.Split('/').Contains(".data"))throw new Exception("无效的包路径");
  string path=root;
  foreach(string component in rel.Split('/')){
   path=Path.Combine(path,component);
   if((File.Exists(path)||Directory.Exists(path))&&(File.GetAttributes(path)&FileAttributes.ReparsePoint)!=0)
    throw new Exception("路径是链接，请手动确认安装位置。 "+path);
  }
  return path;
 }
 static bool Match(string root,string rel,string hash){
  string path=Dest(root,rel);return File.Exists(path)&&HashFile(path)==hash;
 }
 static void CheckRoot(string root,bool remove){
  if(!File.Exists(Path.Combine(root,"vodka.exe")))throw new Exception("请选中使用中的 vodka.exe。");
  if(Process.GetProcessesByName("vodka").Length!=0)throw new Exception("请先正常退出游戏。");
  if(remove)return;
  foreach(string file in new[]{"vise-bundle.json","vise_core.dll","xinput1_4.dll","ViceHook.dll","plugins/vise-luau.asi","plugins/vise-vfs.asi","plugins/vise-textures.asi","scripts/lib/ui_kit_draw.luau","scripts/lib/ui_kit_font.luau","scripts/lib/ui_kit_atlas.png","scripts/lib/game_ui.luau","scripts/lib/prompt_helpers.luau","scripts/lib/list_menu_helpers.luau"}){
   if(!File.Exists(Dest(root,file)))throw new Exception("缺少 "+file+"。请先安装完整的 VISE Runner 0.9.8 或更高兼容版。");
  }
  string bundle=File.ReadAllText(Path.Combine(root,"vise-bundle.json"));
  if(!Regex.IsMatch(bundle,@"""version""\s*:\s*""0\.9\.(?:8|9|[1-9][0-9]+)"""))throw new Exception("请先安装 VISE Runner 0.9.8 或更高兼容版。展馆购馆和分期需要该版的银行接口。");
  string config=Path.Combine(root,"vise.ini");
  string s=File.Exists(config)?File.ReadAllText(config):"";
  string scripts=Path.Combine(root,"scripts");
  int count=Directory.GetFiles(scripts,"*.luau").Count(f=>!Path.GetFileName(f).StartsWith("gallery30_",StringComparison.OrdinalIgnoreCase));
  foreach(var pair in new Dictionary<string,int>{{"max_scripts",count+3},{"max_source_bytes",262144}}){
   var m=Regex.Match(s,@"(?im)^\s*"+pair.Key+@"\s*=\s*(\d+)");
   if(m.Success && int.Parse(m.Groups[1].Value)<pair.Value)throw new Exception("vise.ini 的 "+pair.Key+" 需要至少 "+pair.Value+"。请先确认配置。");
  }
  foreach(var f in new[]{"play240.luau","gallery230.luau","shutter_visible221.luau"})if(File.Exists(Path.Combine(scripts,f)))throw new Exception("发现旧版展馆脚本 "+f+"，请先备份并移走旧脚本。");
 }
 static string Run(string root,bool remove,bool verify){
  root=Path.GetFullPath(root);
  CheckRoot(root,remove);
  var manifest=new Dictionary<string,string>(CI);
  using(var sr=new StreamReader(Assembly.GetExecutingAssembly().GetManifestResourceStream("hashes"))){
   string line;
   while((line=sr.ReadLine())!=null){
    string name=line.Substring(66);
    if(!Regex.IsMatch(name,@"^(plugins/EliteMotorsBank\.asi|scripts/((lib/)?gallery30_\w+\.luau|g30_(phone233|shutter221|relay19)/[a-zA-Z0-9_.-]+)|mods/stream/Gallery30/pg\w+\.(zdr|ztyp))$"))throw new Exception("未知文件 "+name);
    manifest.Add(name,line.Substring(0,64));
   }
  }
  const string main="scripts/gallery30_play.luau",phone="scripts/gallery30_phone.luau",bank="plugins/EliteMotorsBank.asi";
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
      if(!Match(root,main,"E2314C9B8C25A82ABFC9B3FD42522DCE8877D1643967435F445CFC41A943E029")||!Match(root,phone,manifest[phone]))throw new Exception("未检测到完整的 V2.9 联动版，已保留原文件。");
      Prior[main]=new[]{"E2314C9B8C25A82ABFC9B3FD42522DCE8877D1643967435F445CFC41A943E029"};
      Prior[phone]=new[]{manifest[phone]};
      manifest.Clear();
      manifest[main]="61C726AA72A244DE1F598CCADB58845BCC0F79BBD036A5161271052359D412F5";
      manifest[phone]="CB5A2F4C16A7DED7AE3066F9E2DC16BBAFE17876569DC81742F99DB1C10FDF31";
      files[main]="compat/034/"+main;files[phone]="compat/034/"+phone;
      remove=false;
    }else{
      Prior[main]=Prior[main].Concat(new[]{manifest[main]}).ToArray();
      manifest[main]="E2314C9B8C25A82ABFC9B3FD42522DCE8877D1643967435F445CFC41A943E029";
      files[main]="compat/combined";
    }
  }else if(Match(root,main,"61C726AA72A244DE1F598CCADB58845BCC0F79BBD036A5161271052359D412F5")||Match(root,main,"E2314C9B8C25A82ABFC9B3FD42522DCE8877D1643967435F445CFC41A943E029")){
    throw new Exception("发现商城联动脚本，缺少对应的商城文件，已停止。");
  }
  var plan=new List<string>();
  var keep=new List<string>();
  var assets=new HashSet<string>(manifest.Keys.Where(n=>n.StartsWith("mods/")).Select(n=>Path.GetFileName(n)),CI);
  string stream=Dest(root,"mods/stream");
  if(!remove&&Directory.Exists(stream))CheckModels(root,stream,assets);
  foreach(var item in manifest){
   string dest=Dest(root,item.Key);
   if(!remove&&Directory.Exists(dest))throw new Exception("发现同名但内容不同的文件，已停止安装。请备份并移走冲突文件。\n"+dest);
   if(File.Exists(dest)){
    string actual=HashFile(dest);
    if(actual!=item.Value){
     if(!IsPrior(item.Key,actual)){
      if(!remove)throw new Exception("发现同名但内容不同的文件，已停止安装。请备份并移走冲突文件。\n"+dest);
      keep.Add(item.Key);
     }else plan.Add(item.Key);
    }else if(remove)plan.Add(item.Key);
   }else if(!remove)plan.Add(item.Key);
  }
  if(remove && verify)return "仅检查卸载";
  if(remove){
   foreach(string name in plan.OrderByDescending(n=>n.EndsWith(".luau"))){
    string dst=Dest(root,name);
    if(File.Exists(dst)){
     string h=HashFile(dst);
     if(h==manifest[name]||IsPrior(name,h))File.Delete(dst);
    }
   }
   foreach(string dir in manifest.Keys.Select(n=>Path.GetDirectoryName(Dest(root,n))).Distinct(CI).OrderByDescending(d=>d.Length)){
    try{if(Directory.Exists(dir)&&!Directory.EnumerateFileSystemEntries(dir).Any())Directory.Delete(dir,false);}catch{}
   }
   return "已移除 "+plan.Count+" 个展馆文件。保留存档、馆藏和其他 MOD。\n另保留修改过的文件 "+keep.Count+" 个。";
  }
  if(verify)return "待安装 "+plan.Count+" 个文件。";
  var written=new List<string>();
  var madeDirs=new List<string>();
  var backups=new Dictionary<string,byte[]>();
  try{
   using(var z=new ZipArchive(Assembly.GetExecutingAssembly().GetManifestResourceStream("package"))){
    foreach(string name in plan.OrderBy(n=>n.EndsWith(".luau"))){
      var e=z.GetEntry(files.ContainsKey(name)?files[name]:name);
      if(e==null)throw new Exception("安装包缺少 "+name);
      string dest=Dest(root,name);
      bool existed=File.Exists(dest);
      if(existed){
       string h=HashFile(dest);
       if(h!=manifest[name]&&!IsPrior(name,h))throw new Exception("发现同名但内容不同的文件，已停止安装。\n"+dest);
       backups[dest]=File.ReadAllBytes(dest);
       var backup=Dest(root,"Gallery30Backup/v29/"+h+"-"+Path.GetFileName(name)+".bak");
       Directory.CreateDirectory(Path.GetDirectoryName(backup));
       if(!File.Exists(backup))File.Copy(dest,backup,false);
       if(HashFile(backup)!=h)throw new Exception("原文件备份校验失败，请检查 "+backup);
      }
      string dir=Path.GetDirectoryName(dest);
      for(string d=dir;d!=null&&!Directory.Exists(d);d=Path.GetDirectoryName(d))if(!madeDirs.Contains(d))madeDirs.Add(d);
      Directory.CreateDirectory(dir);
      using(var input=e.Open())using(var output=new FileStream(dest,existed?FileMode.Create:FileMode.CreateNew,FileAccess.Write,FileShare.None)){
      written.Add(dest);
      input.CopyTo(output);
     }
     if(HashFile(dest)!=manifest[name])throw new Exception("校验失败 "+name);
    }
   }
  }catch{
   foreach(string file in written.AsEnumerable().Reverse()){try{if(backups.ContainsKey(file))File.WriteAllBytes(file,backups[file]);else File.Delete(file);}catch{}}
   foreach(string d in madeDirs.OrderByDescending(d=>d.Length)){try{Directory.Delete(d,false);}catch{}}
   throw;
  }
  if(revert)return "已恢复商城 0.3.4 对应的展馆脚本，保留商城及其共用提额组件。";
  return (elite?"已保留 ELITE 商城联动。":"")+(bankReady?"已安装活期提额组件。":"本次只安装展馆。活期提额需要 VISE 0.9.10 和游戏 1.0.2.1。")+"\n已安装 "+plan.Count+" 个文件，共 "+manifest.Count+" 个文件通过校验。\n以后从原来的 VODKA 启动器进入 PLAYER，打开游戏手机查看 GALLERY。";
 }
 static void CheckModels(string root,string folder,HashSet<string> assets){
  foreach(string file in Directory.GetFiles(folder)){
   string name=Path.GetFileName(file);
   if(assets.Contains(name)&&!CI.Equals(file,Dest(root,"mods/stream/Gallery30/"+name)))throw new Exception("发现重复的流式模型。请先备份并处理冲突。\n"+file);
  }
  foreach(string dir in Directory.GetDirectories(folder))if((File.GetAttributes(dir)&FileAttributes.ReparsePoint)==0)CheckModels(root,dir,assets);
 }
 TextBox box=new TextBox();
 Label status=new Label();
 Button add=new Button(),del=new Button();
 void ControlAt(Control c,int x,int y,int w,int h,string text){
  c.SetBounds(x,y,w,h);c.Text=text;Controls.Add(c);
 }
 void Caption(string s,int x,int y,int width,int size,Color color){
  var t=new Label{ForeColor=color,Font=new Font("Microsoft YaHei UI",size,FontStyle.Bold,GraphicsUnit.Pixel),TextAlign=ContentAlignment.MiddleLeft};
  ControlAt(t,x,y,width,size+18,s);
 }
 void Avatar(string key,int x){
  var img=Image.FromStream(Assembly.GetExecutingAssembly().GetManifestResourceStream(key));
  var pic=new PictureBox();
  pic.Paint+=delegate(object sender,PaintEventArgs e){
   int d=pic.Width;
   var g=e.Graphics;g.SmoothingMode=System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
   g.InterpolationMode=System.Drawing.Drawing2D.InterpolationMode.HighQualityBicubic;
   using(var circle=new System.Drawing.Drawing2D.GraphicsPath()){
    circle.AddEllipse(2,2,d-5,d-5);g.SetClip(circle);
    g.DrawImage(img,new Rectangle(2,2,d-5,d-5),key=="forum"?new Rectangle(26,6,103,103):new Rectangle(0,0,267,267),GraphicsUnit.Pixel);
    g.ResetClip();using(var pen=new Pen(Color.FromArgb(232,200,144),2))g.DrawPath(pen,circle);
   }
  };ControlAt(pic,x,179,76,76,"");
 }
 void Style(Button b,bool primary){
  b.FlatStyle=FlatStyle.Flat;b.FlatAppearance.BorderSize=0;b.Cursor=Cursors.Hand;
  b.BackColor=primary?Color.FromArgb(232,200,144):Color.FromArgb(43,49,57);
  b.ForeColor=primary?Color.Black:Color.White;
 }
 Setup(){
  Text=TitleText;Font=new Font("Microsoft YaHei UI",15,GraphicsUnit.Pixel);
  AutoScaleDimensions=new SizeF(96,96);AutoScaleMode=AutoScaleMode.Dpi;ClientSize=new Size(700,530);StartPosition=FormStartPosition.CenterScreen;
  MaximizeBox=false;FormBorderStyle=FormBorderStyle.FixedDialog;BackColor=Color.FromArgb(17,21,26);ForeColor=Color.White;
  Color gold=Color.FromArgb(232,200,144),soft=Color.FromArgb(179,191,202);
  Caption("G A L L E R Y   3 0",30,15,430,34,gold);
  Caption("V2.9   /   私人展馆",513,24,175,17,soft);
  Caption("本 MOD 是免费的",32,78,620,26,Color.White);
  Caption("你要是花钱买了那是傻逼",33,117,620,18,gold);
  Avatar("forum",32);Avatar("douyin",374);
  Caption("3DM 论坛",122,179,218,14,soft);
  Caption("那些不算什么ミ",120,207,233,21,Color.White);
  var user=Controls[Controls.Count-1];user.Cursor=Cursors.Hand;
  user.Click+=delegate{Process.Start("https://bbs.3dmgame.com/space-uid-6645855.html");};
  Caption("抖音",464,179,185,14,soft);Caption("王先生",462,207,190,21,Color.White);
  ControlAt(new Panel{BackColor=Color.FromArgb(62,69,78)},34,278,632,1,"");
  Caption("安装位置",32,293,610,18,Color.White);
  ControlAt(new Label{ForeColor=soft},34,333,632,27,"先退出游戏并备份存档，再选择包含 vodka.exe 的目录。");
  box.BackColor=Color.FromArgb(36,42,50);box.ForeColor=Color.White;box.Font=new Font(Font.FontFamily,18,GraphicsUnit.Pixel);
  ControlAt(box,35,371,512,33,"");
  var browse=new Button();ControlAt(browse,558,365,108,42,"浏览目录");Style(browse,false);
  browse.Click+=delegate{using(var d=new FolderBrowserDialog{Description="选择包含 vodka.exe 的文件夹",ShowNewFolderButton=false})if(d.ShowDialog()==DialogResult.OK)box.Text=d.SelectedPath;};
  ControlAt(status,34,419,632,29,"含活期提额 · 推荐 VISE 0.9.10   /   手机桌面按 Ctrl + G");status.ForeColor=soft;
  var link=new LinkLabel{LinkColor=gold,VisitedLinkColor=gold};ControlAt(link,34,470,230,32,"获取 VISE 前置");
  link.LinkClicked+=delegate{Process.Start(Vise);};
  ControlAt(del,370,457,127,46,"卸载展馆");ControlAt(add,510,457,156,46,"安装 / 升级");Style(add,true);Style(del,false);
  add.Click+=delegate{Go(false);};del.Click+=delegate{Go(true);};
 }
 void Go(bool remove){
  if(box.Text.Trim().Length==0){status.Text="请选择包含 vodka.exe 的游戏目录。";return;}
  if(remove&&MessageBox.Show("保留馆藏和存档。独立版会移除展馆及提额组件。联动版会退回商城 0.3.4 配套脚本。\n卸载提额前，请先将活期余额降至剧情上限以内。继续吗？",TitleText,MessageBoxButtons.YesNo)!=DialogResult.Yes)return;
  try{
   UseWaitCursor=true;status.Text="正在检查文件，请稍候…";status.Refresh();
   string done=Run(box.Text.Trim().Trim('"'),remove,false);status.Text="操作完成。";
   MessageBox.Show(done,TitleText);
  }catch(Exception e){status.Text="操作未完成。";MessageBox.Show(e.Message,TitleText,MessageBoxButtons.OK,MessageBoxIcon.Warning);}
  finally{UseWaitCursor=false;}
 }
 [STAThread]static int Main(string[] args){
  if(args.Length==2&&(args[0]=="--check"||args[0]=="--install")){
   try{Run(args[1],false,args[0]=="--check");return 0;}catch(Exception){return 1;}
  }
  Application.EnableVisualStyles();Application.Run(new Setup());return 0;
 }
}
