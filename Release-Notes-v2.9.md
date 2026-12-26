# Gallery 30 私人汽车展览馆 · V2.9 发布说明

**王先生制作** ｜ Windows 64 位 ｜ GTA VI 1.0.2.1 离线单人 ｜ VODKA 0.9.1 ｜ VISE Runner 0.9.10（推荐）

> **发布状态：V2.9。** 已完成脚本编译、实存档副本模拟、提额组件模拟及临时目录安装验证；**新版本尚未进行游戏内完整实测**。升级前请备份 `data`、`scripts\.data\gallery30_play.json` 与真实存档。

V2.9 仍是共用版：装进真实 VODKA 的 `scripts\`、`mods\stream\Gallery30\`（以及匹配时的 `plugins\EliteMotorsBank.asi`），从原 VODKA 启动器进入 PLAYER。30 席、手机 GALLERY、全款或 12 期购馆、登记/叫车/回馆沿用 V2.7。

## 1. 概要

- **送到的车不会因为等候自动撤回**：手机叫车在车辆通过落地检查、写入馆外记录后完成交付。取消此前的 60 秒无人接车、离开 35 米和上车 25 秒未起步自动撤回。
- **从馆内开车出门**：在驾驶员坐稳、场景加载完成后确认交付；上车等候或临时下车都可保留车辆。60 秒换车冷却仍保留。
- **车未驶离交付点时**：人在车外按 **U** 可以主动撤回停稳、无人且无战利品的车。
- **追踪器与误判处理**：加载已登记的展车时过滤已知追踪器配件；交车前和首次驾驶时复查车辆归属，保留绿色地图车标。未领取或正在驾驶的车不会只凭盗抢标记判定为已出售；馆外实体突然失效时保留借车记录，供重启核对。
- **部分车位异常时仍可以叫正常车辆**：读档后复查失效的展车记录，仅在确认旧实体消失、车位空闲、存档记录一致时按原记录重建。某辆车校验失败时，其他正常车辆可独立申请叫车；手机会区分「正在核对车辆」和「车辆未就绪」。交易未完成、存档冲突、未购买、逾期、冷却等限制仍然有效。
- **活期账户自动提额**：集成与 Elite Motors 共用的活期提额组件 `EliteMotorsBank.asi`，无需额外安装修改器。
- **安装与兼容**：保留原启动器和原存档；EXE 自动识别配套的 Elite Motors 0.3.4。独立版可使用手动 ZIP。
- **未合并另发的灯光热更新**：本版灯光资源和进馆开灯条件保持原版；个别存档二次进馆黑灯的问题仍待实机排查。

## 2. 更新内容

### 2.1 送到的车不会因为等候自动撤回

- 手机叫车在车辆通过落地检查、写入馆外记录后完成交付。
- 取消此前的 60 秒无人接车、离开 35 米、上车 25 秒未起步自动撤回。
- 从馆内开车出门时，在驾驶员坐稳、场景加载完成后确认交付；上车等候或临时下车都可保留车辆。
- 60 秒换车冷却仍保留。
- 车未驶离交付点时，人在车外按 **U** 可以主动撤回停稳、无人且无战利品的车。

### 2.2 处理追踪器与误判

- 加载已登记的展车时过滤已知追踪器配件。
- 交车前和首次驾驶时复查车辆归属，保留绿色地图车标。
- 未领取或正在驾驶的车不会只凭盗抢标记判定为已出售。
- 馆外实体突然失效时保留借车记录，供重启核对。

### 2.3 部分车位异常时仍可以叫正常车辆

- 读档后复查失效的展车记录。仅在确认旧实体消失、车位空闲、存档记录一致时按原记录重建。
- 某辆车校验失败时，其他正常车辆可独立申请叫车。
- 手机会区分「正在核对车辆」和「车辆未就绪」。
- 交易未完成、存档冲突、未购买、逾期、冷却等限制仍然有效。

### 2.4 活期账户自动提额

- 集成与 Elite Motors 共用的活期提额组件，无需额外安装修改器。
- 适用版本、实际额度和卸载注意事项见下方及安装说明。
- 安装器在匹配的 GTA 1.0.2.1、VISE 0.9.10 环境自动安装 `plugins/EliteMotorsBank.asi`；VISE 0.9.8 / 0.9.9 只安装展馆。
- 对已解锁的活期账户档位提额，每个匹配的额度槽目标为 **2,500 万游戏币**；可用空间随剧情和余额变化，不直接加钱，不提高钱包、储蓄或保险箱上限。请避免同时开启其他提额功能。
- 可在 `vise.log` 搜索 `[EMBANK]`：`ready` 表示组件启动，`active` 表示已核对额度，`skipped` 表示未应用。
- 不同章节、重启后的超额资金保留尚未完整验证；卸载或停用前请先把余额降回剧情允许范围并备份。

### 2.5 安装与兼容

- 保留原启动器和原存档。
- EXE 自动识别配套的 Elite Motors 0.3.4；已装 Elite Motors 0.3.4 的玩家请用 EXE，它会自动保留商城联动。
- 独立版可使用手动 ZIP；手动 ZIP 仅用于独立展馆，不包含车辆商城，不适合覆盖商城联动版。
- EXE 可从原版 V2.7、V2.8 升级；遇到未知改版或热修脚本会停止，以免静默覆盖用户修改。
- 本版**未合并另发的灯光热更新**：灯光资源和进馆开灯条件保持原版；个别存档二次进馆黑灯的问题仍待实机排查。

## 3. 安装与升级

1. 确认 Windows 64 位、游戏 1.0.2.1 离线单人；先装好 VODKA 与完整 VISE Runner，推荐 VISE 0.9.10（<https://github.com/letilav0/VISE/releases/tag/v0.9.10>）。安装器只检查前置，商城、Menyoo 和车库 99 均非必需。
2. 正常保存并退出游戏。把 `data` 与 `scripts\.data` 复制到安全位置。
3. 推荐运行 `Gallery30-Setup.exe`，点「浏览目录」选择包含 `vodka.exe` 的目录，点「安装 / 升级」。EXE 和手动 ZIP 只选一种。
4. 从原来的 VODKA 启动器进入 PLAYER，打开游戏手机，点 **GALLERY**。图标没出现时，停在手机桌面按 **Ctrl + G**，也可以按住 **LB + RB** 再按 Xbox **X**。
5. 展馆售价 **$1,888,888**，支持 12 期。买馆后在喷漆店服务页长按 **G** 或按住右摇杆登记；进出馆在门口按住 **E**、Xbox **A** 或 PS **×**；叫车时请在馆外步行，并选择附近有空位的道路。

**手动 ZIP**：确认前置符合要求并已备份；解压后把「游戏目录」里的 `scripts`、`mods` 合并到包含 `vodka.exe` 的目录；用 VISE 0.9.10 与游戏 1.0.2.1 时，再合并 `plugins`。不要把「游戏目录」外层文件夹放进去。已有其他修改版同名文件时不要直接覆盖。

**升级**：EXE 可识别原版 V2.7、V2.8；已装 Elite Motors 0.3.4 时用 EXE，自动保留商城联动。遇到未知改版或热修脚本会停止。

## 4. 适用环境

- Windows 64 位；GTA VI **1.0.2.1** 离线单人；**VODKA 0.9.1**。
- **VISE Runner 0.9.10（推荐；EXE 支持 0.9.8 / 0.9.9 仅安装展馆，0.9.10 才安装活期提额组件）**。
- 安装器检查前置，不会改 `vise.ini`；建议在 `[luau]` 显式设置 `max_source_bytes = 524288`、`max_storage_bytes = 131072`。
- 展馆记录：`VODKA\scripts\.data\gallery30_play.json`（不在游戏存档里；升级/卸载前先退出游戏并备份）。

## 5. 验证范围与已知限制

- **本版尚未进行游戏内完整实测**；验证范围为：脚本编译、实存档副本模拟、提额组件模拟、临时目录安装/升级/卸载验证。
- **灯光**：本版未合并另发的灯光热更新；灯光资源与进馆开灯条件保持原版，个别存档二次进馆黑灯仍待实机排查。
- **提额组件**：不同章节、重启后的超额资金保留尚未完整验证；与其它提额功能可能冲突，请勿同时开启。
- **商城联动**：EXE 只识别配套的 Elite Motors 0.3.4；商城版本未知/缺文件时会停止，不改动商城。
- **安装器不会自动备份世界存档**；它会把即将替换的已知脚本备份到 `Gallery30Backup\v29`。请自行备份 `data` 与 `scripts\.data`。
- 手动 ZIP 仅用于独立展馆；不包含车辆商城，不适合覆盖商城联动版。

## 6. 数据、卸载与回滚

- 数据：`scripts\.data\gallery30_play.json`；卸载脚本不会删除馆藏记录。
- 卸载：关闭游戏，再次运行 `Gallery30-Setup.exe`，选择同一目录，点「卸载展馆」。独立版会移除匹配的文件并保留存档与馆藏；已装 Elite Motors 0.3.4 时，此操作只把共用脚本恢复到商城 0.3.4 配套版，保留商城和提额组件。
- 卸载或停用提额组件前，请先把活期余额降回剧情允许的范围并备份。
- 回滚：安装器会把被替换的已知脚本备份到 `VODKA\Gallery30Backup\v29\`；按备份文件名恢复并重启游戏。

## 7. 发布文件

- `Gallery30-Setup.exe` — 安装 / 升级 / 卸载（推荐，含联动识别与提额组件选择）
- `Gallery30-Manual.zip` — 手动覆盖包（仅独立展馆）
- `README.txt` — 本说明（纯文本）
- `Release-Notes.md` — 本发布说明
- `Gallery30-SHA256.txt` — 发布文件校验表
- `安装说明.txt`、`更新说明.txt` — 原包附带说明

SHA-256（二进制，与发布包同名文件一致）：

- `Gallery30-V2.9-Setup.exe`：`9EF4A684CDDD8650720AD7ACEB33ED7F06328965F40947278E52B288ADA083DD`
- `Gallery30-V2.9-Manual.zip`：`8363946BD2C999DB13C02E7B7AE9151A93F9DD56416D8038E9AC78987B5A6B29`

> 发布文件的最终散列请以 Release 附件 `Gallery30-SHA256.txt` 为准；payload 逐文件散列以 `src/v2.9/hashes`（531 行）为准。

---

## English summary

Gallery 30 V2.9 (shared edition): delivered cars are no longer auto-withdrawn after the 60 s no-pickup / 35 m leave / 25 s no-start timers; delivery is committed after the landing check and outside record is written, and by handover when driving out of the gallery. Added tracker filtering and ownership re-checks, safe recovery of stale showroom records without blocking other cars, and the shared EliteMotorsBank checking-account limit component (VISE 0.9.10, GTA 1.0.2.1). EXE detects Elite Motors 0.3.4 and preserves its integration; manual ZIP is standalone-only. **Not fully tested in-game**; the separately released lighting hotfix is not merged in this version.
