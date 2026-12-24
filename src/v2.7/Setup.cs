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
[assembly:AssemblyVersion("2.7.0.0")]
class Setup : Form {
 const string Vise="https://github.com/letilav0/VISE/releases/tag/v0.9.8";
 const string TitleText="Gallery 30   /   V2.7 正式版";
 static readonly StringComparer CI=StringComparer.OrdinalIgnoreCase;
 // Older gallery30_play.luau builds we recognise: the V2.6 Beta release, and the unpublished hotfix16
 // dev build that our live test D:\Vodka used. For both, every other manifest file is unchanged, so
 // the V2.7 installer may upgrade in place and the uninstaller may remove the old play script too.
 static readonly Dictionary<string,string[]> Prior=new Dictionary<string,string[]>(CI){
  {"scripts/gallery30_play.luau",new[]{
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
 static void CheckRoot(string root,bool remove){
  if(!File.Exists(Path.Combine(root,"vodka.exe")))throw new Exception("请选中使用中的 vodka.exe。");
  if(Process.GetProcessesByName("vodka").Length!=0)throw new Exception("请先正常退出游戏。");
  if(remove)return;
  foreach(string file in new[]{"vise-bundle.json","vise_core.dll","xinput1_4.dll","ViceHook.dll","plugins/vise-luau.asi","plugins/vise-vfs.asi","plugins/vise-textures.asi","scripts/lib/ui_kit_draw.luau","scripts/lib/ui_kit_font.luau","scripts/lib/ui_kit_atlas.png","scripts/lib/game_ui.luau","scripts/lib/prompt_helpers.luau","scripts/lib/list_menu_helpers.luau"}){
   if(!File.Exists(Dest(root,file)))throw new Exception("缺少 "+file+"。请先安装完整的 VISE Runner 0.9.8。");
  }
  string bundle=File.ReadAllText(Path.Combine(root,"vise-bundle.json"));
  if(!Regex.IsMatch(bundle,@"""version""\s*:\s*""0\.9\.8"""))throw new Exception("请先安装 VISE Runner 0.9.8。展馆购馆和分期需要该版的银行接口。");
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
    if(!Regex.IsMatch(name,@"^(scripts/((lib/)?gallery30_\w+\.luau|g30_(phone233|shutter221|relay19)/[a-zA-Z0-9_.-]+)|mods/stream/Gallery30/pg\w+\.(zdr|ztyp))$"))throw new Exception("未知文件 "+name);
    manifest.Add(name,line.Substring(0,64));
   }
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
      var e=z.GetEntry(name);
      if(e==null)throw new Exception("安装包缺少 "+name);
      string dest=Dest(root,name);
      bool existed=File.Exists(dest);
      if(existed){
       string h=HashFile(dest);
       if(h!=manifest[name]&&!IsPrior(name,h))throw new Exception("发现同名但内容不同的文件，已停止安装。\n"+dest);
       backups[dest]=File.ReadAllBytes(dest);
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
  return "已安装 "+plan.Count+" 个文件，共 "+manifest.Count+" 个文件通过校验。\n以后从原来的 VODKA 启动器进入 PLAYER，打开游戏手机查看 GALLERY。";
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
 Setup(){
  Text=TitleText; AutoScaleMode=AutoScaleMode.Dpi;ClientSize=new Size(590,326);StartPosition=FormStartPosition.CenterScreen;
  MaximizeBox=false;FormBorderStyle=FormBorderStyle.FixedDialog;Font=new Font("Microsoft YaHei UI",10);
  var head=new Label();head.Font=new Font(Font.FontFamily,16,FontStyle.Bold);
  ControlAt(head,22,18,550,42,"GALLERY 30   /   展馆共用版");
  ControlAt(new Label(),24,67,544,54,"使用原来的 VODKA 启动器、存档与其他 MOD；可直接从 V2.6 Beta 升级。\n请先退出游戏并备份存档，再选择平时使用的 vodka.exe。");
  ControlAt(box,24,129,440,30,"");
  var browse=new Button();ControlAt(browse,475,125,90,35,"浏览…");
  browse.Click+=delegate{using(var d=new OpenFileDialog{Filter="VODKA|vodka.exe",FileName="vodka.exe"})if(d.ShowDialog()==DialogResult.OK)box.Text=Path.GetDirectoryName(d.FileName);};
  var link=new LinkLabel();ControlAt(link,24,178,220,26,"获取 VISE Runner 0.9.8");
  link.LinkClicked+=delegate{Process.Start(Vise);};
  ControlAt(status,24,210,548,41,"只安装展馆文件，保留原有配置。");
  ControlAt(del,271,260,130,44,"卸载此版本"); ControlAt(add,410,260,155,44,"检查并安装");
  add.Click+=delegate{Go(false);}; del.Click+=delegate{Go(true);};
 }
 void Go(bool remove){
  if(box.Text.Trim().Length==0){status.Text="请点击浏览，选择 vodka.exe。";return;}
  if(remove&&MessageBox.Show("只移除与本版清单一致（含 V2.6 Beta 旧版）的展馆文件，保留馆藏。继续吗？",TitleText,MessageBoxButtons.YesNo)!=DialogResult.Yes)return;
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
