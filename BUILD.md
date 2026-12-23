# 源码及构建说明

## V2.6 共用版（当前版本）

新源码位于 `src/v2.6/`；仓库 `src/modules/`、`src/G.cs`、`src/Shutter.cs` 保留为 v2.5.7 独立版源码。

- `src/v2.6/Setup.cs` — 共用版安装器源码（C# WinForms）。内嵌两个资源：`hashes`（= `files.sha256`）与 `package`（= `Gallery30-Manual.zip`）。同哈希跳过、异内容停止、530 文件逐项校验、卸载只删清单一致文件并清理空目录；需要 VISE Runner 0.9.8。
- `src/v2.6/build.py` — 从 v2.5.7 基线模块生成共用版 5 个 Luau 脚本与清单；读取基线 `work/dist257/pack/Gallery30/` 的 `modules/`、`runtime/scripts/`、`runtime/mods/stream/addon/`，并应用 `cut.luau`、`scene.luau` 及 H1/H3/M1/M2 等补丁。脚本注释与测试桩会在生成时去除。
- `src/v2.6/cut.luau`、`scene.luau` — 游戏内过场绘制与 57 组场景模型就地搭建。
- `src/v2.6/scripts/` — 生成后的 5 个 Luau：`gallery30_play.luau`、`gallery30_phone.luau`、`gallery30_lights.luau`、`lib/gallery30_cut.luau`、`lib/gallery30_scene.luau`。
- `src/v2.6/files.sha256` — 530 个 payload 文件的 SHA-256 清单（`64 位大写十六进制 + 两个空格 + 正斜杠相对路径`）。
- `README.txt`、`Release-Notes-v2.6.md` — 包内手册与发布说明。

主脚本 `gallery30_play.luau` 当前 221,628 字节，低于 VISE 0.9.8 默认 `max_source_bytes` 262,144；不要继续增长而不复核。`vise.ini` 的 `[luau] max_scripts` 需要 ≥ 现有顶层非 Gallery30 `.luau` 数 + 3。

### 重编安装器（在 Windows x64 + .NET Framework 4.x 下）

```bat
csc /nologo /target:winexe /platform:x64 /optimize+ ^
  /r:System.dll /r:System.Core.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll ^
  /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll ^
  /resource:files.sha256,hashes /resource:Gallery30-Manual.zip,package ^
  /out:Gallery30-Setup.exe Setup.cs
```

`Gallery30-Manual.zip` 顶层为 `scripts/`、`mods/stream/Gallery30/`，另有 `Gallery30-Docs/files.sha256`、`Gallery30-Docs/README.txt`；安装器只按 `files.sha256` 安装 530 个 payload 文件，不安装 `Gallery30-Docs`。

### 校验

`Gallery30-SHA256.txt` 为发布包内的发布文件校验表；`src/v2.6/files.sha256` 是 payload 的逐文件校验表。当前 v2.6-beta 发布：
- `Gallery30-Setup.exe` SHA-256 `802117002105e5e9fe7e02cc06452d225ce97f1ff1b15299eb13014a55790896`
- `Gallery30-Manual.zip` SHA-256 `30c669221998885965655dca0ce4b6c61bd328c9b4615a7dba23d45665a193a8`

## V2.5.7 独立版（历史）

`src/modules` 的六份 Luau 与 v2.5.7 手动包逐文件一致；`src/G.cs` 为独立版安装器/启动器，`src/Shutter.cs` 为过场组件。旧构建方式见 git 历史。
