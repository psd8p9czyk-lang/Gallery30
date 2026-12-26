# 源码及构建说明

## V2.9（当前版本）

当前源码快照位于 `src/v2.9/`，取自 2026-12-27 的 Release29 构建目录：

- `build.py`、`dispatch_fix.py`、`delivery_fix.py`、`purchase-mods.luau`、`road-handover.luau`、`missing.luau`、`watch.luau` — V2.9 的生成/补丁步骤。
- `play27.luau`（= V2.7/V2.8 原版 `gallery30_play.luau`，`3B84BC1C…`）、`phone28.luau`（`51714A65…`）、`em034.luau`（Elite Motors 0.3.4 的 play 基线，`61C726AA…`）— 构建基线。
  V2.9 **没有**合并另发的“灯光热修1”（`retain30` / `CLAIM MISS` / `STALE CLAIM`）；`build.py` 里仍有相应断言，灯光资源与进馆开灯条件保持原版。
- `pack.py`、`manual.py`、`Setup28.cs`、`Setup.cs`、`files.sha256`（基线清单 530 行）、`hashes`（最终 payload 清单 531 行）— 打包与安装器。
- `scripts/` — 发布时生成的最终 Luau：`gallery30_play.luau`（241,928 B）、`gallery30_phone.luau`（77,635 B）、`gallery30_lights.luau`、`lib/gallery30_cut.luau`、`lib/gallery30_scene.luau`。
- `check-delivery.py`、`check-dispatch.py`、`test-exit.py` — 本次的模拟检查脚本。

构建时 `build.py` 依赖外部基线 `V280-Phone/payload.zip` 与 `EliteMotors/v03/package`（不随仓库分发）；
`pack.py` 生成 `payload.zip`、`hashes` 与 `Setup.cs`；`manual.py` 生成手动 ZIP；随后在 Windows x64 + .NET Framework 4.x 下用
`csc` 把 `hashes`（资源名 `hashes`）与 `payload.zip`（资源名 `package`）嵌入 `Setup.cs`，得到 `Gallery30-V2.9-Setup.exe`。
最终发布附件按 V2.7 的惯例使用 `Gallery30-Setup.exe` / `Gallery30-Manual.zip`（与 `Gallery30-V2.9-*` 同名文件的字节/哈希一致）。

发布物与校验：

- `Gallery30-Setup.exe` = `Gallery30-V2.9-Setup.exe`，SHA-256 `9EF4A684CDDD8650720AD7ACEB33ED7F06328965F40947278E52B288ADA083DD`
- `Gallery30-Manual.zip` = `Gallery30-V2.9-Manual.zip`，SHA-256 `8363946BD2C999DB13C02E7B7AE9151A93F9DD56416D8038E9AC78987B5A6B29`
- Release 的 `Gallery30-SHA256.txt` 为最终发布附件校验表；`src/v2.9/hashes` 是 payload 逐文件校验表（531 行）。
- V2.9 的验证范围：脚本编译、实存档副本模拟、提额组件模拟、临时目录安装/升级/卸载验证；**尚未进行游戏内完整实测**。

## V2.7 正式版（历史）

当前源码位于 `src/v2.7/`；`src/v2.6/` 保留为 V2.6 Beta 源码，仓库 `src/modules/`、`src/G.cs`、`src/Shutter.cs` 保留为 v2.5.7 独立版源码。

- `src/v2.7/Setup.cs` — V2.7 共用版安装器源码（C# WinForms，程序集 `2.7.0.0`，未签名）。内嵌两个资源：`hashes`（= `files.sha256`）与 `package`（= `Gallery30-Manual.zip`）。同哈希跳过、异内容停止、530 文件逐项校验、卸载只删清单一致文件并清理空目录；需要 VISE Runner 0.9.8 并校验 13 个关键文件与 `vise.ini` 上限。新增 **V2.6 Beta 原地升级**：`Prior` 表内置 V2.6 Beta 发布包与 hotfix16 实机测试构建（未公开发布）两个 `gallery30_play.luau` 旧哈希，命中时只替换该脚本；卸载时同样删除旧哈希文件。
- `src/v2.7/build.py` — 从 v2.5.7 基线生成共用版 5 个 Luau 脚本与清单；读取 `work/dist257/pack/Gallery30/` 的模块和运行时资源，应用 `cut.luau`、`scene.luau` 以及 V2.6 共用版与 V2.6 Beta 之后 hotfix1–16 的全部补丁。生成时去除注释与测试桩、写入 `-- Gallery 30 2.7` banner，逐个检查脚本大小 < 262144 与资源数量，重算 `files.sha256` 并打包 `Gallery30-Manual.zip`（zip 另含 `Gallery30-Docs/README.txt`、`Gallery30-Docs/files.sha256`）。
- `src/v2.7/cut.luau`、`scene.luau` — 游戏内过场绘制与 57 组场景模型就地搭建。
- `src/v2.7/scripts/` — 生成后的 5 个 Luau：`gallery30_play.luau`（236,078 B）、`gallery30_phone.luau`（74,881 B）、`gallery30_lights.luau`（8,058 B）、`lib/gallery30_cut.luau`（2,473 B）、`lib/gallery30_scene.luau`（3,861 B）。
- `src/v2.7/files.sha256` — 530 个 payload 文件的 SHA-256 清单（`64 位大写十六进制 + 两个空格 + 正斜杠相对路径`）。**发布前请以最终重建生成的 `files.sha256` 与 `Gallery30-SHA256.txt` 为准；本说明不固化会随重建变化的散列值。**
- `README.txt`、`Release-Notes-v2.7.md`（= 发布包 `Release-Notes.md`）— 包内手册与发布说明。

主脚本 `gallery30_play.luau` 当前 236,078 字节（约 231 KiB），低于 VISE 0.9.8 默认 `max_source_bytes` 262,144；继续增长前请复核。`vise.ini` 的 `[luau] max_scripts` 需要 ≥ 现有顶层非 Gallery30 `.luau` 数 + 3；建议显式设 `max_source_bytes = 524288`、`max_storage_bytes = 131072`（安装器不检查后者，也不改 `vise.ini`）。

### 构建顺序（work/v270）

1. 准备基线 `work/dist257/pack/Gallery30/`（v2.5.7 独立版的模块与运行时资源），以及 `work/v270/` 下的 `build.py`、`cut.luau`、`scene.luau`、`Setup.cs`、`README.txt` 与 `release-docs/Release-Notes.md`。`github/src/v2.7/` 是发布时的源码快照。
2. 运行 `python build.py`：从基线重建 `payload/`、5 个脚本、`files.sha256` 与 `Gallery30-Manual.zip`（内含 `Gallery30-Docs/README.txt`、`Gallery30-Docs/files.sha256`；**README 更新后必须重跑，否则 zip 内仍是旧手册**）。
3. 在 Windows x64 + .NET Framework 4.x 下用 `csc` 编译 `Setup.cs`，将刚生成的 `files.sha256`（资源名 `hashes`）与 `Gallery30-Manual.zip`（资源名 `package`）嵌入，输出 `dist/Gallery30-Setup.exe`。
4. 运行 `python package_release.py`：把 `dist/Gallery30-Setup.exe`、`Gallery30-Manual.zip`、`README.txt`、`release-docs/Release-Notes.md` 复制到 `outputs/Gallery30-V2.7/` 并生成 `Gallery30-SHA256.txt`（4 个发布文件）。须在最终构建与 README 定稿后执行。
5. 发布前校验：Luau 编译 5/5、VISE 校验器 0 errors；`files.sha256` 530 行与 payload / zip 全量匹配；zip 内 `Gallery30-Docs/README.txt` 已含 V2.7；`Gallery30-Setup.exe --check` / `--install` 幂等；V2.6 Beta → V2.7 升级、卸载与冲突保护回归（`work/v270/installer-sim/`、`reviews/`）。
6. 发布源码快照：把最终 `build.py`、`Setup.cs`、`cut.luau`、`scene.luau`、`files.sha256` 与 `scripts/` 同步到 `github/src/v2.7/`，确保与发布包一致。

### 重编安装器（在 Windows x64 + .NET Framework 4.x 下）

```bat
csc /nologo /target:winexe /platform:x64 /optimize+ ^
  /r:System.dll /r:System.Core.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll ^
  /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll ^
  /resource:files.sha256,hashes /resource:Gallery30-Manual.zip,package ^
  /out:Gallery30-Setup.exe Setup.cs
```

在含 `files.sha256`、`Gallery30-Manual.zip` 与 `Setup.cs` 的目录运行（项目实际把输出放到 `work/v270/dist/Gallery30-Setup.exe`）。`Gallery30-Manual.zip` 顶层为 `scripts/`、`mods/stream/Gallery30/`，另有 `Gallery30-Docs/files.sha256`、`Gallery30-Docs/README.txt`；安装器只按 `files.sha256` 安装 530 个 payload 文件，不安装 `Gallery30-Docs`。

### 校验

`Gallery30-SHA256.txt` 为发布包内 4 个发布文件的校验表（`Gallery30-Setup.exe`、`Gallery30-Manual.zip`、`README.txt`、`Release-Notes.md`）；`src/v2.7/files.sha256` 是 payload 的逐文件校验表（530 行）。散列随 `build.py` / `Setup.cs` 重建与 README 打包变化，**一律以最终生成的 `outputs/Gallery30-V2.7/Gallery30-SHA256.txt` 与 `src/v2.7/files.sha256` 为准**，不要沿用旧构建或旧版本的哈希。V2.6 Beta 及更早版本的哈希以对应 Release 页为准。

## V2.6 Beta（历史）

`src/v2.6/` 保留 V2.6 Beta 发布源码（`Setup.cs`、`build.py`、`cut.luau`、`scene.luau`、`files.sha256` 与 `scripts/`）；V2.6 的安装器与脚本已由 V2.7 取代，仅作历史参考与旧版升级对照。`src/v2.6/Setup.cs` 不含 V2.7 的 `Prior` 升级逻辑。

## V2.5.7 独立版（历史）

`src/modules` 的六份 Luau 与 v2.5.7 手动包逐文件一致；`src/G.cs` 为独立版安装器/启动器，`src/Shutter.cs` 为过场组件。旧构建方式见 git 历史。
