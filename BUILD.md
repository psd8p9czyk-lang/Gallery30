# 源码及资源说明

`src/modules` 中的六份 Luau 脚本与本版手动包逐文件核对一致。主控制器是 play240.luau，手机界面是 gallery230.luau。文件名保留旧版存储标识，勿随意改名。

`src/G.cs` 包含图形安装器和独立启动器，`src/Shutter.cs` 为过场组件。使用 Windows .NET Framework 4.x 的 x64 C# 编译器，在 src 目录运行以下命令。

```bat
csc /target:winexe /platform:x64 /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll /out:Gallery30.exe G.cs
csc /target:winexe /platform:x64 /out:ShutterMask.exe Shutter.cs
```

模型、贴图、过场和音效只随 Gallery30-Manual.zip 发布。使用已校验的手动包作为资源底包，在全新目录中替换 modules 及对应程序，再按原格式重新生成 files.sha256（每行大写 SHA-256、两个空格、相对路径，使用正斜杠，排除校验表自身）。将 Gallery30 目录整体压缩，保留顶层目录名，勿混入运行后的存档或日志。

把新压缩包放在 src 目录，以下命令将其嵌入安装器。

```bat
csc /target:winexe /platform:x64 /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll /resource:Gallery30-Manual.zip,package /out:Gallery30-Setup.exe G.cs
```
