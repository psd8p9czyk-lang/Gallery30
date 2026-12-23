# Gallery 30 · 私人汽车展览馆

**三十席，留给舍不得卖的车。**

![Gallery 30 展馆封面](cover.png)

王先生制作 · Windows x64 · 离线单人 · **v2.6 Beta 共用版**

在雷奥奈达拥有一间私人汽车展览馆。左右各十五席，分段亮灯。第一辆停什么，由你决定。

> **V2.6 是共用版 Beta。** 安装进你正在用的 VODKA 目录，从原来的 VODKA 启动器进入 PLAYER，使用真实存档并与其他 MOD 共用 VISE 0.9.8。**尚未完成整局实机验证**，尝鲜前请先备份存档与 `scripts\.data\gallery30_play.json`。

## 下载与安装

请打开本仓库的 **Releases**，选择 **v2.6-beta**。新手下载 `Gallery30-Setup.exe`，手动安装下载 `Gallery30-Manual.zip`。完整说明见 [Release Notes](Release-Notes-v2.6.md) 与包内 `README.txt`。

**适用环境**：Windows 64 位；GTA VI **1.0.2.1** 离线单人；VODKA **0.9.1**；**VISE Runner 0.9.8（必需）**。旧版 VISE 请先备份再升级：[VISE 0.9.8](https://github.com/letilav0/VISE/releases/tag/v0.9.8)。AllGarages99 不是前置。

1. 关闭游戏，先备份真实存档。
2. 运行 `Gallery30-Setup.exe`，点「浏览」选中平时使用的 `vodka.exe`，点「检查并安装」。  
   手动版：把 `Gallery30-Manual.zip` 里的 `scripts\` 和 `mods\` 直接解压到 VODKA 根目录（没有顶层 `Gallery30\` 文件夹）。
3. 以后照常从**原来的 VODKA 启动器**进入 PLAYER，不用再找 `Gallery30.exe`。手机里很快会出现 **GALLERY**；展馆场景约 5–10 秒搭好，再逐步还原已登记的展车。

**旧 V2.5.7 独立版用户**：不要用旧 `Gallery30-Setup.exe` 安装 V2.6；旧 `Gallery30\` 文件夹留作备份。若 `VODKA\scripts\` 里有 `play240.luau`、`gallery230.luau` 或 `shutter_visible221.luau`，请先备份并移走，否则安装器会停止。旧独立版的存档副本与馆藏**不会自动迁移**；`scripts\.data\play240.json` 手动复制为 `scripts\.data\gallery30_play.json` 的说明见 Release Notes（未实机验证）。

## 从第一辆车开始

手机 GALLERY 可全款购馆（$1,888,888）或零首付分 12 期，每 7 个游戏日扣款一次。逾期暂停进馆和叫车，补缴后恢复。

| 操作 | 键盘 | Xbox | PlayStation |
| --- | --- | --- | --- |
| 大围栏喷漆室登记 | G | RS | R3 |
| 步行进出、驾驶位出馆、门口停车归还 | E | A | × |

以上操作均长按 0.8 秒。请使用未在原版登记、没有战利品的车辆。登记后继续驾驶，手机显示馆外并预留车位。换车前让所有人下车，等上次派车满 60 秒。回馆时自动整备车辆。

## 数据与卸载

- 购馆、分期、藏车和叫车冷却记录：`VODKA\scripts\.data\gallery30_play.json`（VISE 存储，不在游戏存档里）。
- 更新/卸载前先正常退出游戏，备份真实存档与 `gallery30_play.json`。
- 卸载：关闭游戏，运行 `Gallery30-Setup.exe`，选同一个 `vodka.exe`，点「卸载此版本」。只删除与本版清单 SHA-256 完全一致的展馆文件；修改过的文件、存档、馆藏和其他 MOD 会保留。旧版与冲突文件不会被覆盖——安装器发现同名不同内容会停止并给出路径。

## 测试范围与限制

- V2.6 只做了静态审查、沙盒安装/卸载测试与真实目录安装验证；**游戏内流程（手机显示、过场、灯光、扣款、登记、叫车及与其他 MOD 同时运行）尚未实机确认**。
- 过场改用 VISE 游戏内界面绘制；若 `gameui.picture_load` 不接受 JPG，会退回卷帘动画；若绘制后端失败，进出可能约 2.5 秒后取消。
- 场景约 5–10 秒搭好；若约 24 秒后提示「展馆资源未就绪」，手机/购馆仍可用，但灯光与入馆不可用，请检查 VISE 0.9.8 与 `mods\stream\Gallery30` 是否完整后重启。
- 记录默认上限 64 KiB；30 车满馆是否够用未实机验证。建议在 `vise.ini` 的 `[luau]` 显式设置 `max_source_bytes = 524288` 与 `max_storage_bytes = 131072`（本版不会自动改 `vise.ini`）。
- 初始化/存储错误可能只写入 `vise.log`，游戏内没有提示。反馈请附版本、复现步骤、日志片段，并遮盖个人信息。
- 程序与安装器未签名，请核对 Release 中的 SHA-256。

[版本记录](CHANGELOG.md) · [源码及构建说明](BUILD.md) · [V2.6 Release Notes](Release-Notes-v2.6.md) · [PortWatch 页面](https://portwatch-vi.xyz/mods/#gallery-30-private-car-gallery)
