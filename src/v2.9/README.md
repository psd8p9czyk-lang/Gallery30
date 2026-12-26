# Gallery 30 V2.9 源码快照

本目录是 2026-12-27 发布时的 V2.9 构建快照，顶层说明见仓库根目录 `BUILD.md` 的 V2.9 一节。

- `build.py` — 由 `play27.luau`、`phone28.luau`、`em034.luau` 生成独立版与商城联动版的 `gallery30_play.luau` / `gallery30_phone.luau`。
- `dispatch_fix.py`、`delivery_fix.py`、`purchase-mods.luau`、`road-handover.luau`、`missing.luau`、`watch.luau` — V2.9 的补丁/检查片段。
- `pack.py`、`manual.py`、`Setup28.cs`、`Setup.cs`、`files.sha256`、`hashes` — 打包、手动 ZIP 与安装器（`Setup.cs` 是最终生成版）。
- `scripts/` — 发布时生成的 5 个最终 Luau（`gallery30_play.luau` = `83ED3EF2…`，241,928 B；`gallery30_phone.luau` = `D4238EC3…`，77,635 B；灯光/cut/scene 同 V2.7）。
- `check-delivery.py`、`check-dispatch.py`、`test-exit.py` — 本次模拟检查脚本。
- `douyin.png`、`forum.png` — 安装器头像素材。

注意：V2.9 **没有**合并另发的灯光热修（`retain30` / `STALE CLAIM` / `CLAIM MISS`）；`build.py` 中也保留对应断言。发布二进制（EXE/ZIP）在 GitHub Release v2.9，不在源码目录内。
