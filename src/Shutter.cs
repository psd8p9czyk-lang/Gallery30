using System;
using System.IO;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Imaging;
using System.Windows.Forms;
using System.Runtime.InteropServices;

sealed class Shutter : Form {
 [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr hwnd,out Rectangle rect);
 [DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr hwnd,ref Point p);
 [DllImport("user32.dll")] static extern bool IsIconic(IntPtr hwnd);
 [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
 sealed class Host : IWin32Window { public IntPtr Handle { get;set; } }
 [StructLayout(LayoutKind.Sequential)]
 struct Info{ public int size,width,height;public short planes,bits;public int compression,bytes,x,y,used,important; }
 [DllImport("gdi32.dll")] static extern int StretchDIBits(IntPtr dc,int x,int y,int w,int h,int a,int b,int sw,int sh,IntPtr data,ref Info info,uint use,uint rop);
 readonly Host host=new Host();
 readonly Process game;
 readonly StreamReader log;
 readonly string dir, trace;
 readonly Timer timer=new Timer();
 readonly Stopwatch clock=new Stopwatch();
 string clip,partial="";
 int last,shown,errors;
 Bitmap frame;
 double fade=-1;
 protected override bool ShowWithoutActivation { get{return true;} }
 protected override CreateParams CreateParams {get{var cp=base.CreateParams;cp.ExStyle|=0x08000000|0x80;return cp;}}
 protected override void WndProc(ref Message m){if(m.Msg==0x84){m.Result=new IntPtr(-1);return;}base.WndProc(ref m);}
 void Note(string s){File.AppendAllText(trace,DateTime.Now.ToString("HH:mm:ss.fff")+" "+s+Environment.NewLine);}
 Shutter(string[] args) {
  game=Process.GetProcessById(int.Parse(args[0]));
  dir=args[2];trace=args[3];
  if(!game.ProcessName.Equals("vodka",StringComparison.OrdinalIgnoreCase)) throw new Exception("Invalid host");
  var f=new FileStream(args[1],FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete);
  f.Seek(0,SeekOrigin.End);log=new StreamReader(f);
  Text="Gallery30 Shutter";FormBorderStyle=FormBorderStyle.None;ShowInTaskbar=false;
  StartPosition=FormStartPosition.Manual;DoubleBuffered=false;BackColor=Color.Black;
  timer.Interval=15;timer.Tick+=delegate {try{TickFilm();}catch(Exception e){Hide();Note(e.GetType().Name);Application.ExitThread();}};
  ClearFlag();timer.Start();Note("ready "+game.Id);
 }
 const string Flag="vise.exports.provide(\"g30.shutter.visible\",function() return true end)\n";
 string FlagPath {get{return Path.Combine(Directory.GetParent(dir).FullName,"shutter_visible221.luau");}}
 bool sent;
 void ClearFlag(){
  if(File.Exists(FlagPath) && File.ReadAllText(FlagPath)==Flag) File.Delete(FlagPath);
  sent=false;
 }
 void Finish(){
  ClearFlag();
  Hide();if(frame!=null){frame.Dispose();frame=null;}
  if(clip!=null)Note(clip+" drawn="+shown+" errors="+errors+" duration="+clock.ElapsedMilliseconds);
  clip=null;clock.Reset();fade=-1;Opacity=1;
 }
 void TickFilm(){
  if(game.HasExited){Finish();Application.ExitThread();return;}
  string data=log.ReadToEnd();
  if(data.Length>0){
   string[] lines=(partial+data).Split('\n');partial=lines[lines.Length-1];
   for(int i=0;i<lines.Length-1;i++){
    string line=lines[i];int at=line.IndexOf("[CUT221] ");
    if(at<0)continue;
    string msg=line.Substring(at+9);
    if(msg.StartsWith("start EXIT ")||msg.StartsWith("start REVEAL ")){
     Finish();clip=msg.StartsWith("start EXIT ")?"EXIT":"REVEAL";
     last=shown=errors=0;painted=-1;clock.Start();Note("start "+clip);
    }else if(clip!=null && msg.StartsWith(clip+" ")){
     if(msg.Contains(" ready "))fade=clock.Elapsed.TotalSeconds;else Finish();
    }
   }
  }
  if(clip==null)return;
  double t=clock.Elapsed.TotalSeconds;
  if(t>33 || (fade>=0 && t-fade>.29)){Finish();return;}
  if(host.Handle==IntPtr.Zero)host.Handle=game.MainWindowHandle;
  Rectangle r;Point pt=new Point();
  if(host.Handle==IntPtr.Zero || IsIconic(host.Handle) || !GetClientRect(host.Handle,out r) || !ClientToScreen(host.Handle,ref pt) || r.Width<32){Hide();return;}
  if(Bounds.Location!=pt || Bounds.Size!=r.Size)Bounds=new Rectangle(pt,r.Size);
  int n=1+(int)(24*t);
  if(n!=last && last<=192){
   if(frame!=null){frame.Dispose();frame=null;}
   if(n<=192){
    try{frame=new Bitmap(Path.Combine(dir,clip+"-"+n.ToString("000")+".jpg"));}
    catch{errors++;}
   }
   last=n;
  }
  if(!Visible)Show(host);
  if(fade>=0)Opacity=Math.Max(.01,1-(t-fade)/.29);
  if(last!=painted || t>7.65)Refresh();
  if(!sent && shown>=2 && errors==0 && t<2 && Visible && !File.Exists(FlagPath)){
   using(var f=new FileStream(FlagPath,FileMode.CreateNew,FileAccess.Write,FileShare.None)){
    byte[] bytes=System.Text.Encoding.ASCII.GetBytes(Flag);f.Write(bytes,0,bytes.Length);
   }
   sent=true;Note(clip+" covered "+clock.ElapsedMilliseconds+"ms");
  }
 }
 int painted=-1;
 protected override void OnPaintBackground(PaintEventArgs e){}
 protected override void OnPaint(PaintEventArgs e){
  double t=clock.Elapsed.TotalSeconds;
  var g=e.Graphics;if(frame==null || painted<0 || Width*9!=Height*16)g.Clear(Color.Black);
  if(frame!=null){
   float s=Math.Min(ClientSize.Width/1280f,ClientSize.Height/720f);
   var info=new Info{size=40,width=1280,height=-720,planes=1,bits=32};
   var bits=frame.LockBits(new Rectangle(0,0,1280,720),ImageLockMode.ReadOnly,PixelFormat.Format32bppRgb);
   var dc=g.GetHdc();
   try {
    int n=StretchDIBits(dc,(int)((Width-1280*s)/2),(int)((Height-720*s)/2),(int)(1280*s),(int)(720*s),0,0,1280,720,bits.Scan0,ref info,0,0xcc0020);
    if(n<=0)errors++;
   }finally{g.ReleaseHdc(dc);frame.UnlockBits(bits);}
   if(painted!=last)shown++;
   if(t>7.65)using(var b=new SolidBrush(Color.FromArgb(Math.Min(255,(int)((t-7.65)*730)),Color.Black)))g.FillRectangle(b,ClientRectangle);
  }else if(t>=8 && fade<0){
   g.FillRectangle(Brushes.DimGray,Width/2-72,Height*88/100,144,2);
   g.FillRectangle(Brushes.White,Width/2-72+(int)(54*(1-Math.Cos(t*4.5))),Height*88/100,36,2);
  }
  painted=last;
 }
 [STAThread] static void Main(string[] args){
  SetProcessDPIAware();
  using(var app=new Shutter(args)){Application.Run();app.log.Dispose();}
 }
}
