using System;
using System.IO;
using System.Text;
using System.Diagnostics;
using System.Windows.Forms;
using System.Drawing;
using System.Threading;
using System.Text.RegularExpressions;
using System.Security.Cryptography;
using System.Collections.Generic;
using System.IO.Compression;
using P=System.IO.Path;
using F=System.IO.File;
using D=System.IO.Directory;
class G {
 const string Vise="https://github.com/letilav0/VISE/releases/tag/v0.9.8";
 static string root=AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\'),v=P.GetDirectoryName(root);
 static string[] files={"vodka.exe","SDL3.dll","xinput1_4.dll","ViceHook.dll","vise_core.dll","vise-bundle.json","plugins/vise-luau.asi","plugins/vise-mnk.asi","plugins/vise-textures.asi","plugins/vise-vfs.asi","scripts/lib/ui_kit_draw.luau","scripts/lib/game_ui.luau","scripts/lib/ui_kit_atlas.png","D3D12/D3D12Core.dll"};
 static string PathAt(string dir,string name){return P.Combine(dir,name);}
 static string Hash(string path){using(var h=SHA256.Create())using(var f=F.OpenRead(path)){return BitConverter.ToString(h.ComputeHash(f)).Replace("-","");}}
 static void Guard(string dir){if(D.Exists(dir)&&(F.GetAttributes(dir)&FileAttributes.ReparsePoint)!=0)throw new Exception("请使用普通目录 "+dir);}
 static void Copy(string src,string dst,bool replace){D.CreateDirectory(P.GetDirectoryName(dst));if(!F.Exists(dst)||replace) F.Copy(src,dst,replace);}
 static void Tree(string src,string dst,bool replace){
 Guard(src);Guard(dst);D.CreateDirectory(dst);
 foreach(string f in D.GetFiles(src))if(!f.EndsWith(".bak")&&!f.EndsWith(".log"))Copy(f,P.Combine(dst,P.GetFileName(f)),replace);
 foreach(string d in D.GetDirectories(src))Tree(d,P.Combine(dst,P.GetFileName(d)),replace);
 }
 static string Check(string dir){
 if(!F.Exists(P.Combine(dir,"vodka.exe")))throw new Exception("请选择含 vodka.exe 的 VODKA 目录。请先配置并运行一次原版。");
 string list="";
 foreach(var f in files)if(!F.Exists(P.Combine(dir,f)))list+="\r\n"+f;
 if(list!="")throw new Exception("缺少前置文件，请修复 VODKA 或安装 VISE Runner 0.9.8。"+list);
 string m=F.ReadAllText(P.Combine(dir,"vise-bundle.json"));
 if(!Regex.IsMatch(m,"\u0022version\u0022\\s*:\\s*\u00220[.]9[.]8\u0022".Replace("\u0022","\"")))throw new Exception("需要 VISE Runner 0.9.8。请先自行备份前置并安装对应版本。");
 string g=P.Combine(dir,"game-dir.txt");
 if(!F.Exists(g))throw new Exception("请先在 VODKA 配置游戏路径，缺少 game-dir.txt。");
 var exe=P.Combine(F.ReadAllText(g).Trim().Trim('"'),"game_scarlett_master.exe");
 if(!F.Exists(exe))throw new Exception("请更正 game-dir.txt 指向的游戏目录。");
 return exe;
 }
 static void Verify(string dir){
 foreach(string line in F.ReadAllLines(P.Combine(dir,"files.sha256"))){
 string file=line.Substring(66);if(Hash(P.Combine(dir,file))!=line.Substring(0,64))throw new Exception("文件校验失败，请重新解压 "+file);}
 }
 static void Idle(){if(Process.GetProcessesByName("vodka").Length>0)throw new Exception("请先正常退出正在运行的 VODKA。");}
 static void Install(string dir){
 Idle();Check(dir);Guard(dir);
 string dst=P.Combine(dir,"Gallery30"),stage=dst+".install-"+Guid.NewGuid().ToString("N");
 Guard(dst);
 if(D.Exists(dst)&&!F.Exists(P.Combine(dst,"Gallery30.package")))throw new Exception("同名文件夹已存在，请先另存。");
 D.CreateDirectory(stage);
 using(var z=new ZipArchive(typeof(G).Assembly.GetManifestResourceStream("package"))){
 foreach(var e in z.Entries){
 if(!e.FullName.StartsWith("Gallery30/"))throw new Exception("安装包目录无效");
 string target=P.GetFullPath(P.Combine(stage,e.FullName.Substring(10)));
 if(!target.StartsWith(stage+"\\",StringComparison.OrdinalIgnoreCase))throw new Exception("安装路径无效");
 D.CreateDirectory(P.GetDirectoryName(target));e.ExtractToFile(target);
 }}
 Verify(stage);
 string backup=dst+".backup-"+DateTime.Now.ToString("yyyyMMdd-HHmmss");
 if(D.Exists(dst)){
 string old=P.Combine(dst,"runtime");
 foreach(string name in new[]{"data","scripts/.data","bindings.ini"}){var path=P.Combine(old,name);var to=P.Combine(stage,"runtime",name);if(D.Exists(path))Tree(path,to,false);else if(F.Exists(path))Copy(path,to,false);}
 D.Move(dst,backup);
 }
 try{D.Move(stage,dst);}catch{if(D.Exists(backup)&&!D.Exists(dst))D.Move(backup,dst);throw;}
 }
 static void Setup(){
 Application.EnableVisualStyles();
 var f=new Form{Text="Gallery 30   /   安装",ClientSize=new Size(615,315),StartPosition=FormStartPosition.CenterScreen,Font=new Font("Microsoft YaHei UI",10),BackColor=Color.FromArgb(19,24,30),ForeColor=Color.White,FormBorderStyle=FormBorderStyle.FixedDialog,MaximizeBox=false};
 var gold=Color.FromArgb(235,205,147);
 f.Controls.Add(new Label{Text="G A L L E R Y   3 0",Font=new Font("Georgia",22),ForeColor=gold,Left=25,Top=22,Width=560,Height=48});
 f.Controls.Add(new Label{Text="选择含 vodka.exe 的文件夹   ·   仅支持离线单人 1.0.2.1",Left=28,Top=81,Width=565,Height=26});
 var box=new TextBox{Left=30,Top=115,Width=442,Text=F.Exists(P.Combine(root,"vodka.exe"))?root:""};
 var browse=new Button{Text="浏览…",Left=482,Top=111,Width=102,Height=34,ForeColor=Color.Black,BackColor=Color.White};
 browse.Click+=delegate{using(var d=new OpenFileDialog{Filter="VODKA|vodka.exe",Title="选择 vodka.exe"})if(d.ShowDialog()==DialogResult.OK)box.Text=P.GetDirectoryName(d.FileName);};
 var go=new Button{Text="检查并安装",Left=390,Top=240,Width=194,Height=48,BackColor=gold,ForeColor=Color.Black,FlatStyle=FlatStyle.Flat};
 var link=new LinkLabel{Text="获取 VISE Runner 0.9.8",Left=30,Top=254,Width=305,LinkColor=gold};
 link.LinkClicked+=delegate{Process.Start(Vise);};
 var tip=new Label{Text="前置仅检测，不会自动下载。展馆和存档副本使用独立目录。\r\n再次安装时备份旧版，并保留馆藏。安装后双击 Gallery30.exe。",Left=27,Top=166,Height=64,Width=570};
 go.Click+=delegate{try{go.Enabled=false;go.Text="正在校验…";go.Refresh();var dir=P.GetFullPath(box.Text.Trim().Trim('"'));Install(dir);MessageBox.Show("安装完成。双击 Gallery30.exe 启动。","Gallery 30");Process.Start(P.Combine(dir,"Gallery30"));f.Close();}catch(Exception e){MessageBox.Show(e.Message,"未安装");}finally{go.Enabled=true;go.Text="检查并安装";}};
 f.Controls.AddRange(new Control[]{box,browse,go,link,tip});Application.Run(f);
 }
 static string rt=P.Combine(root,"runtime");
 static Process game;
 static string Q(string a){return "\""+a+"\"";}
 static void Wait(string exp,int sec){
 string log=P.Combine(rt,"vise.log");
 DateTime until=DateTime.Now.AddSeconds(sec);
 while(DateTime.Now<until){
 if(game.HasExited)throw new Exception("游戏已经退出。请查看 runtime 下的日志。");
 if(F.Exists(log))using(var fs=new FileStream(log,FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete))using(var sr=new StreamReader(fs)){
 string s=sr.ReadToEnd();
 if(Regex.IsMatch(s,@"\[G30\] (RECOVERY BLOCKED|RECOVER CONFLICT|BLOCKED storage|TICK ERROR)|on_tick handler stopped|Luau execution budget exceeded"))throw new Exception("展馆初始化受阻。请保留存档并检查 runtime/vise.log。");
 if(Regex.IsMatch(s,exp))return;
 }
 Thread.Sleep(350);
 }
 throw new Exception("加载超时，请查看 runtime/vise.log。"+exp);
 }
 static string[] scripts={"status","enter","parts","play240","studio","gallery230"};
 static void Add(string n){Copy(P.Combine(root,"modules",n+".luau"),P.Combine(rt,"scripts",n+".luau"),false);}
 static void Clean(){
 foreach(string n in scripts){string dst=P.Combine(rt,"scripts",n+".luau");
 if(F.Exists(dst)){if(Hash(dst)!=Hash(P.Combine(root,"modules",n+".luau")))throw new Exception("检测到修改的脚本，请备份后移出 "+dst);F.Delete(dst);}}
 }
 static void Prepare(bool test){
 Verify(root);Guard(rt);D.CreateDirectory(rt);Clean();
 foreach(var name in files)Copy(P.Combine(v,name),P.Combine(rt,name),true);
 foreach(var name in new[]{"D3D12","scripts/lib","shader-replace"})if(D.Exists(P.Combine(v,name)))Tree(P.Combine(v,name),P.Combine(rt,name),true);
 foreach(var name in new[]{"bindings.ini","ViceHook.ini","game-dir.txt"})if(F.Exists(P.Combine(v,name)))Copy(P.Combine(v,name),P.Combine(rt,name),name=="game-dir.txt");
 Copy(P.Combine(root,"config.ini"),P.Combine(rt,"vise.ini"),true);
 string data=P.Combine(rt,"data");
 if(!D.Exists(data)){
 string src=P.Combine(v,"data");
 if(!test&&D.Exists(src)&&MessageBox.Show("是否将当前 VODKA 游戏存档复制到展馆专用目录？\n选择否将从新档开始。两边进度不会同步。","首次启动",MessageBoxButtons.YesNo)==DialogResult.Yes){
 string tmp=data+"-"+Guid.NewGuid().ToString("N");D.CreateDirectory(tmp);
 foreach(var sub in D.GetDirectories(src)){
 string id=P.GetFileName(sub);if(!Regex.IsMatch(id,"^[a-fA-F0-9]{8,16}$"))continue;
 foreach(var n in new[]{"saves","storage","settings.ini"}){string path=P.Combine(sub,n);string dest=P.Combine(tmp,id,n);if(D.Exists(path))Tree(path,dest,false);else if(F.Exists(path))Copy(path,dest,false);}
 }
 if(D.GetDirectories(tmp).Length==0)throw new Exception("未找到角色存档，请先运行原版并保存游戏。");
 D.Move(tmp,data);
 }else D.CreateDirectory(data);
 }
 }
 static void RunGame(){
 Idle();string exe=Check(v);Prepare(false);
 string log=P.Combine(rt,"vise.log");
 if(F.Exists(log))F.Move(log,log+Guid.NewGuid().ToString("N"));
 var info=new ProcessStartInfo(P.Combine(rt,"vodka.exe"),"run "+Q(exe)+" --execute --console series-x -- -skipToIIS"){WorkingDirectory=rt,UseShellExecute=false,CreateNoWindow=true};
 var env=info.EnvironmentVariables;
 env["LARP_GAME_DIR"]=P.GetDirectoryName(exe);env["LARP_DATA_DIR"]=P.Combine(rt,"data");env["LARP_SDL_PATH"]=rt;
 foreach(string k in new[]{"CACHE","DLSS","FSR","STREAMLINE"})env["LARP_"+k+(k=="CACHE"||k=="STREAMLINE"?"_DIR":"_PATH")]=P.Combine(v,k.ToLowerInvariant());
 env["LARP_FRAME_GEN"]="0";env["LARP_FRAME_GENERATION"]="off";env["LARP_GAME_LANGUAGE"]="zh-CN";env["LARP_PROMPTS"]="auto";
 env["LARP_LAZY_PIPELINES"]="1";env["LARP_FRAME_RATE"]="60";
 game=Process.Start(info);
 try{
 Thread.Sleep(4000);Add("status");Wait(@"\[ST30\] fade=true .*loading=false",420);Thread.Sleep(5000);
 string sh=P.Combine(rt,"shutter.log");if(F.Exists(sh))F.Move(sh,sh+Guid.NewGuid().ToString("N"));
 var mask=Process.Start(new ProcessStartInfo(P.Combine(root,"ShutterMask.exe"),game.Id+" "+Q(log)+" "+Q(P.Combine(rt,"scripts","g30_shutter221"))+" "+Q(sh)){WorkingDirectory=root,UseShellExecute=false,CreateNoWindow=true});
 for(int i=0;i<50&&!mask.HasExited&&!F.Exists(sh);i++)Thread.Sleep(100);
 if(mask.HasExited||!F.Exists(sh))throw new Exception("过场组件启动失败");
 Add("enter");Wait(@"\[LAB30\] state=present",60);Add("parts");Wait(@"\[LAB30\] PARTS 56/56",80);
 Add("play240");Wait(@"\[G30\] READY (\d+)/\1 failed=0 blocked=0",200);Add("studio");Add("gallery230");
 }catch(Exception e){MessageBox.Show(e.Message+"\n请正常退出游戏后重试。","Gallery 30");}
 finally{game.WaitForExit();Clean();}
 }
 [STAThread]static int Main(string[] args){
 bool test=args.Length==2&&args[0]=="--test";
 try{
 if(test){
 string dir=P.GetFullPath(args[1]);
 if(!F.Exists(P.Combine(dir,"Gallery30.test-only")))throw new Exception("missing test marker");
 if(typeof(G).Assembly.GetManifestResourceNames().Length>0)Install(dir);
 else{Check(v);Prepare(true);foreach(string n in scripts)Add(n);Clean();}
 return 0;}
 if(typeof(G).Assembly.GetManifestResourceNames().Length>0)Setup();else RunGame();
 return 0;
 }catch(Exception e){if(test)F.WriteAllText(P.Combine(root,"test-error.txt"),e.ToString());else MessageBox.Show(e.Message,"Gallery 30");return 1;}
 }
}
