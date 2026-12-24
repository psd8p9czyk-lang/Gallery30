# Gallery 30 私人汽车展览馆 · V2.7 正式版发布说明

**王先生制作** ｜ Windows 64 位 ｜ GTA VI 1.0.2.1 离线单人 ｜ VODKA 0.9.1 ｜ VISE Runner 0.9.8

> **发布状态：正式版。** V2.7 沿用 V2.6 共用版的安装与运行方式，并纳入自 V2.6 Beta 以来的 16 轮热修。2026-12-24 至 12-25 在真实 VODKA + VISE 0.9.8 环境做了多轮实机测试（范围见 §5）。升级前请备份真实存档与 `VODKA\scripts\.data\gallery30_play.json`。

V2.7 仍是 **共用版**：没有独立 `Gallery30.exe`、私有运行时和存档副本，直接装进真实 VODKA 的 `scripts\` 与 `mods\stream\Gallery30\`，从原 VODKA 启动器进入 PLAYER，使用真实存档并与其他 MOD 共用 VISE 0.9.8。30 席、手机 GALLERY、全款或 12 期购馆、叫车与回馆整备沿用 V2.6。

## 1. 概要

- **正式版**：不再标注 Beta。V2.6 Beta 发布时“游戏内流程未验证”的旧声明不再适用于 V2.7；本轮已做多轮实机测试，但覆盖有限（§5），不作“全部场景均已验证”的承诺。
- **只有一个 payload 文件变化**：与 V2.6 Beta 相比，530 个 payload 文件中只有 `scripts/gallery30_play.luau` 不同（236,078 字节；V2.6 Beta 为 221,628 字节）；其余 4 个脚本、57 组场景模型、384 张 JPG、17 张 PNG、10 段 WAV 逐字节相同。
- **可从 V2.6 Beta 原地升级**：安装器识别 V2.6 Beta 发布包（以及本轮实机测试用、未公开发布的 V2.6 hotfix16 开发构建）的 `gallery30_play.luau` 旧哈希，只替换这一个脚本（其余 529 个跳过）；卸载器也会清理这些旧脚本。馆藏与分期记录保留。
- **发布物**：`Gallery30-Setup.exe`、`Gallery30-Manual.zip`、`README.txt`、`Release-Notes.md`、`Gallery30-SHA256.txt`。发布文件散列以 `Gallery30-SHA256.txt` 为准，payload 逐文件散列以 `files.sha256`（`src/v2.7/files.sha256`）为准；**本文不固化最终散列值**。

## 2. 自 V2.6 Beta 以来的变化

### 2.1 全地图 32 家喷漆/改装店均可登记

- 登记行不再只在大围栏喷漆室出现：全地图 32 个 “Pay 'n' Spray & Auto Shops” POI 均可登记——**19 家 Pay 'n' Spray** 与 **13 家独立修车/改装店**（Capri Classic、Coastal Auto Care、…、Whisler Motorsport；完整名单与坐标见脚本 `VIP_SHOPS`）。
- 判定改为**店内 interior ID**：`INTERIOR::GET_INTERIOR_AT_COORDS` 读取所在 interior 并与店点映射比对（要求 POI 80 米内）。31 家店 interior 非 0（如 Downtown=537089、Stockyard=340737、Waxman Island=415745）；只有 **Mud Club Auto Repair** 为 0，改用店点 12 米内、|z|≤10 兜底。
- 旧的大围栏固定区域与 35 米 / 20 米半径触发已移除；店门口外、附近停车场（如 The Windward）不再出现登记行。仍需**人在驾驶位且车辆停稳**（车速 ≤ 0.35）；店内下车/步行/未停稳不显示。
- 长按 **G** / Xbox **RS** / PS **R3** 约 0.8 秒登记，登记免费；登记后继续驾驶，手机显示“馆外”，原位预留。

### 2.2 追踪器与盗抢状态：只在按登记键时清理

- 停进店内不会立刻改动车辆；只有**按下/按住登记键进入登记流程时**，才移除 TRACKER 改装槽（槽内当前物品 + 5 个已知追踪器物品哈希，`VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE`），并设玩家所有、`stolen=false`、`wanted=false`、`alarm=false`、警报时间 0。
- 若按下后追踪器仍未清掉，本次登记中止并提示 **“追踪器仍在移除中，请松开后再按一次登记”**，不写入带追踪器的记录；松开再按一次即可。
- 回馆归还（长按 E 入库 / HOLD-PARK）与手机换车归还时也会再次清理。V2.7 写入的馆藏记录不含追踪器。

### 2.3 馆外车自动归还：登记下一辆时

- 还有一辆馆外车未归还时，把另一辆车开进任意可登记店内并停稳（驾驶员在车上），**仍会显示正常登记行**，同时以 gameTip 与常驻 HUD 提示 **“已有一辆馆外车未归还 / 若继续登记，上一辆将被归还展馆”**。
- 只有**继续长按登记键约 0.8 秒确认**后才执行：上一辆的借出记录写回原展位（读回校验）→ 清除借出键 → 删除馆外旧实体 → 登记新车为新的馆外车。日志：`VIP auto-return armed old=L01` → `AUTO-RETURN L01 … stored; oldCarDeleted=true occupied=…` → `VIP registered outside L02 … after-auto-return=L01`。
- **一次仍只保留一辆馆外车**。若上一辆无法安全归还（被标为 stolen、实体已不在、原展位被占、借出/记录不一致、写回失败等），本次登记**安全中止**并提示“上一辆馆外车未能自动归还，请先开回展馆归还”。
- 自动归还是**记录级归还**：按借出时保存的记录写回原展位并删除馆外实体，**不经过回馆过场，也不执行回馆整备**；若希望旧车按当前状态整备后入馆，请先开回展馆门口长按 E 归还，再登记下一辆。

### 2.4 已售出/丢失的馆外车自动出馆

- 馆外车被游戏判定为已售出（登记时为玩家所有，之后变为 stolen 并持续约 1.5 秒），或车辆实体消失/被替换时，脚本清除借出记录、释放原展位回待机；手机不再列出该车，步行/开车进馆恢复可用。日志 `SOLD …` / `SOLD/LOST …`。
- **读档后的陈旧 stolen 标记**：所有权位不随记录保存，读档后馆外车可能被标成 stolen。V2.7 在首次进入馆外状态时若发现 stolen=true，会立即设回玩家所有/stolen=false，并记日志 `OUT re-own tracked car (stale stolen flag after reload)`，之后再进入正常售出判断；这也保证读档后仍能对上一辆馆外车执行自动归还。

### 2.5 出馆克隆车清理

- 出馆时门口偶发同型号克隆车。V2.7 在**出馆请求（REQUEST）、摆到门口、过场结束/解冻车辆、进入馆外状态**时，以及进入馆外约 **0.6 秒**后再做一次延迟扫描，清理展馆/门口约 23 米内、以及馆外车周围约 26 米内（扫描半径 15/18 米 + 8 米探测余量）、与馆外车同型号、非当前追踪车辆的游离车辆。
- 删除前先 `SET_ENTITY_AS_MISSION_ENTITY`，再用 `VEHICLE::DELETE_VEHICLE`（`ENTITY::DELETE_ENTITY` 对这类克隆无效）；5 米网格、多层高度取样，日志 `STRAY delete` / `STRAY swept`。
- 这是针对已知复现位置的启发式清理，不是全局去重；不保证覆盖所有延迟生成/远距离克隆。仍出现时请正常退出并重启 VODKA：重启清空世界实体，脚本按馆藏记录只生成一辆。

### 2.6 回馆全修、灯光软校验与手机“馆外”徽标

- **回馆全修**：`Club.repair` 先调用 `VEHICLE::SET_VEHICLE_FIXED`（修复车身变形、车门/车窗、部件损伤）与 `_RESET_ALL_VEHICLE_DIRT`（彻底去污），再执行原有的车身/发动机/油箱健康度、内外污垢与泥浆、爆胎修复，并写回记录健康；车辆停回展位后执行。
- **灯光软校验**：DRL、内饰灯等灯态随引擎/车门/座位变化；核对时灯光不一致只记为软提示（`_soft`），不再拒绝取车/叫车/归还。快照与回馆清理会清掉 headlights、fullbeam、aux_drl、interior、brake、indicator 等动态灯态。
- **手机“馆外”徽标**：`out`、`delivery`、`ground`、`pickup`、`prepare`、`move`、`seat`、`place`、`exitSeat`、`coverPark` 整个取车流程中，手机列表与馆外计数都正确显示“馆外”，不再误显示“馆内”。
- **V2.6 已有修复保留**：临时银行接口不可用时本次办理自动取消，不扣款、不写“待核对”；“账单待核对”/“付款记录异常”仍无 APP 恢复入口，请保留记录与 `vise.log` 反馈。启动恢复冲突页、文字 HUD、过场失败取消、场景就地搭建沿用 V2.6。

## 3. 升级与安装

### 3.1 从 V2.6 Beta 升级（推荐）

1. 正常退出游戏；备份真实存档、`VODKA\scripts\.data\gallery30_play.json` 与 `VODKA\scripts\`、`mods\stream\`（稳妥起见整个 VODKA）。
2. 运行 V2.7 的 `Gallery30-Setup.exe`，选中平时用的 `vodka.exe`，点“检查并安装”。
3. 安装器识别 V2.6 Beta（或本轮测试用的 V2.6 hotfix16 开发构建）的 `gallery30_play.luau`，只替换它；其余 529 个文件哈希一致会跳过。**无需先卸载 V2.6 Beta**，馆藏、分期记录与真实存档保留。显示“操作完成”后照常从原 VODKA 启动器进入 PLAYER。

- 改过 V2.6 文件的，安装器按“同名但内容不同”停止并给出路径；先备份并移走该文件，或先卸载旧版再装。
- **装过其他更早 V2.6 测试构建**（既非 V2.6 Beta 发布包，也非 hotfix16 开发构建）：其 play 脚本哈希不在识别范围，会按同名冲突停止；请先备份并移走 `gallery30_play.luau` 再装。
- 卸载器也会清理 V2.6 Beta 与 hotfix16 的旧 `gallery30_play.luau`（与当前清单一致的 530 个文件 + 这两个旧哈希）。

### 3.2 从 V2.5.7 独立版或更早版本

- 不要覆盖旧独立版目录；V2.7 装进真实 `vodka.exe` 所在目录，旧 `Gallery30\` 与 `Gallery30.exe` 留作备份，不会被读取。
- 旧独立版数据不自动迁移：V2.7 使用真实 VODKA 存档，展馆从空馆开始。旧记录在 `Gallery30\runtime\scripts\.data\play240.json`（以旧目录为准），V2.7 读写 `VODKA\scripts\.data\gallery30_play.json`。进阶手工迁移：把旧 `play240.json` 复制改名为 `gallery30_play.json`（仅当目标不存在），**未实机验证**；异常时移走新文件回空馆，不要删旧文件。
- 先移走旧展馆脚本 `VODKA\scripts\play240.luau`、`gallery230.luau`、`shutter_visible221.luau`（任一存在安装器即拒绝安装）。
- 同名冲突会停装：同名但内容不同的文件（旧版残留、其他 MOD、你改过的文件）、同名文件夹占位、`mods\stream` 下 Gallery30 之外的同名流式模型，都会停止并给出路径；备份移走后重装。
- 先升级到 VISE Runner 0.9.8 并确认原版可进 PLAYER。

### 3.3 安装器与环境

- 图形版：关闭游戏，运行 `Gallery30-Setup.exe`（窗口标题 **Gallery 30   /   V2.7 正式版**；主标题 **GALLERY 30   /   展馆共用版**；程序集 2.7.0.0，未签名），选 `vodka.exe` → “检查并安装” → “操作完成”。
- 手动版：`Gallery30-Manual.zip` 顶层为 `scripts/`、`mods/stream/Gallery30/`，另有 `Gallery30-Docs/README.txt`、`Gallery30-Docs/files.sha256`；把 `scripts` 与 `mods` 解压到 VODKA 根目录并保留层级。可先用 `Gallery30-Setup.exe --check "D:\Vodka"` 只读自检（退出码 0 通过 / 1 未通过；无窗口、无控制台输出）；`--install "<VODKA 目录>"` 可无界面安装；**没有 `--uninstall`**，卸载只能走图形界面。
- 安装包 **530 个文件**（5 个 Luau + 525 个资源：57 `.zdr`、57 `.ztyp`、384 张 JPG、17 张 PNG、10 段 WAV），逐文件 SHA-256；安装器只写展馆文件，不改 `vise.ini`，不删其他脚本/MOD/存档，不联网下载前置，**不自动备份**。
- 前置 **VISE Runner 0.9.8**（必需）：安装器校验 `vise-bundle.json` 版本并检查 13 个关键文件（含 `vise_core.dll`、`xinput1_4.dll`、`ViceHook.dll`、`ui_kit_font.luau`、`list_menu_helpers.luau` 等；完整清单由安装器校验）；`scripts\lib` 须完整，不要只留 5 个脚本。
- `vise.ini` 的 `[luau]`：`max_scripts` 需 ≥ `scripts\` 顶层非 `gallery30_*.luau` 文件数 + 3；`max_source_bytes` 需 ≥ 262144（主脚本当前 236,078 字节）。推荐显式设 `max_source_bytes = 524288`、`max_storage_bytes = 131072`；安装器不检查 `max_storage_bytes`、不改 `vise.ini`。
- 记录在 `VODKA\scripts\.data\gallery30_play.json`（VISE 按脚本隔离的 JSON KV，不在游戏存档里）。容量由 `max_storage_bytes` 决定；默认 64 KiB 接近满馆时可能写入失败，建议 131072。删除它等于清空购馆、分期与藏车记录。

## 4. 适用环境

| 项目 | 要求 |
| --- | --- |
| 系统 | Windows 64 位 |
| 游戏 | GTA VI **1.0.2.1**，离线单人 |
| 启动器 | VODKA **0.9.1** |
| 脚本宿主 | **VISE Runner 0.9.8**（必需） |
| 其他 | AllGarages99 **不是**前置；安装器不捆绑、不下载前置 |

其他 VODKA / VISE / 游戏版本未验证。VISE 下载：<https://github.com/letilav0/VISE/releases/tag/v0.9.8>，选 `VISE-Runner-Bundle-0.9.8-windows-x64.zip`。

## 5. 已知限制与验证范围

**实机验证（2026-12-24 至 12-25，真实 VODKA 0.9.1 + VISE 0.9.8 + GTA VI 1.0.2.1）**

- 本轮多轮实机测试覆盖：启动与 57/57 场景、手机 GALLERY 打开/切页、Waxman Island 店内登记与追踪器移除（`TRACKER stripped`）、到 Downtown 登记第二辆并自动归还 L01（`AUTO-RETURN L01 … oldCarDeleted=true`、`after-auto-return=L01`）、手机“馆外”显示/计数、回馆与叫车/换车、银行分期/扣款的记录核对。末轮日志：手机打开 `status outside canCall=true n=2`，L01 回馆、R01 在馆外。
- **未穷尽**：未逐家人工到访 32 家店（31 家非 0 interior 映射来自探针核对；Mud Club 用 12 米兜底）；自动归还只在部分店铺/情形实机走通，其余为探针与日志核对。未做 30 席满载、完整 12 期周期、长时间挂机、全部车型/改装、所有分辨率与其他 MOD 组合测试；以上为单机结果。
- 自动归还不执行回馆整备（§2.3）；旧车馆外期间的损坏不会随自动归还保存。`SET_VEHICLE_FIXED` 覆盖范围以游戏原生为准，极端变形、脱落件、特殊车型与改装项能否保留未逐一实测；回馆整备不保证恢复所有破损外观。
- 克隆车清理为启发式扫描（§2.5），不保证覆盖所有情况。

**性能与稳定性**

- **馆内帧率可能明显下降**：本机一次会话约 **30 fps**（约 **1304 draws/frame**；57 组场景模型）；另一次约 **31 fps** 的测量中灯光并未激活，灯光实际工作时可能更低。不同显卡/分辨率/画质/其他 MOD 下差异很大。
- **灯光潜在 GPU 开销**：从正门进入时，灯光脚本可能连续提交大量 `GRAPHICS::DRAW_LIGHT_WITH_RANGE` 调用，可能带来额外 GPU 开销。
- **瞬时卡顿**：手机 GALLERY 首次打开约 **75 ms** 卡顿（图集/纹理加载）；导航（NAV）路线加载也可能增加瞬时 draw 峰值。
- **系统内存压力**：实测环境内存压力较大；长时间运行、多次进出/叫车/登记后的稳定性未充分验证。
- 主控制器脚本出错时，手机 GALLERY 与展馆灯光无法启用，需正常退出并重启 VODKA。`boot_error`、`storage_*`、`catalog`、`export_fleet` 等启动/存储错误可能只写入 `vise.log` 的 `BLOCKED`/`WARN`/`ERROR`，游戏内无提示；约 30 秒仍无 GALLERY 图标时请先查日志。
- 若上次会话在存车/借出/归还中途退出，启动后手机可能显示“待恢复冲突”并暂停存取；按提示处理并保留 `gallery30_play.json` 与 `vise.log`，不要删除记录文件。
- 场景模型未全部就绪时（约 24 秒提示“展馆资源未就绪…”）：手机 GALLERY、购馆/还款仍可用，但灯光与入馆不可用；检查 VISE 0.9.8 与 `mods\stream\Gallery30` 完整性后重启 VODKA。
- 馆内游戏时钟：灯光脚本会暂停游戏时钟、设为 0:00 并覆盖曝光，离馆恢复；依赖时钟的其他 MOD 可能受影响，购馆分期的 7 个游戏日不会在馆内推进。
- 其他 MOD（AllGarages99、语音导航等）未逐一做共存测试；异常时先停用其他脚本/MOD 排查。

**玩法注意点**

- 登记行是脚本按 interior/店点定位的 VIP 行而非原生菜单；若某家店因游戏版本/加载状态得到不同 interior 或位置，登记行可能不出现。请使用未在原版登记、没有战利品的车辆，不要再点原版登记；原版归属识别存在漏判，无法保证与飞车兄弟等系统排重。
- 一次只保留一辆馆外车（自动归还也遵守）；叫车/换车仍有 60 秒冷却，换车前让所有人下车并停稳旧车。登记免费；购馆/分期仍可能因银行接口不可用临时失败（自动取消，稍后重试）。
- 未实测所有屏幕比例/分辨率、全部 30 车组合与全部车型。

## 6. 卸载、回滚与排查

- **卸载**：关闭游戏 → `Gallery30-Setup.exe` → 选同一个 `vodka.exe` → “卸载此版本” → 确认。只删与清单 SHA-256 一致的本版展馆文件及 V2.6 Beta / hotfix16 旧 `gallery30_play.luau`，清理变空的展馆目录；修改过的文件保留并报告数量（目录保留）；存档、馆藏记录、其他 MOD 与 VISE 文件保留。没有卸载命令行。
- **手动清理**：可删 `scripts\gallery30_*.luau`、`scripts\lib\gallery30_*.luau`、`scripts\g30_phone233\`、`scripts\g30_shutter221\`、`scripts\g30_relay19\`、`mods\stream\Gallery30\` 及 `Gallery30-Docs\`；保留 `scripts\.data\gallery30_play.json` 即可保留馆藏。安装器不改 `vise.ini`，卸载也不会还原它。
- **回滚**：卸载 V2.7 后恢复安装前备份的 VODKA 目录（`scripts\`、`mods\stream\`、`scripts\.data\`、`vise.ini` 等）；旧版程序与哈希以对应 Release 页为准。覆盖/卸载前先备份 `gallery30_play.json`。
- **排查与反馈**：附游戏/VODKA/VISE 版本、车型、步骤、提示原文与 `vise.log` 相关片段（可搜 `[G30]`、`[G260]`、`[CUT221]`、`[G233]`、`TRACKER`、`AUTO-RETURN`、`SOLD`、`STRAY`、`OUT re-own`、`ERROR`、`BLOCKED`）；反馈前遮盖用户名、路径与账户信息。

## English summary

**Gallery 30 V2.7 official** keeps the V2.6 shared edition: it installs into the real VODKA folder, launches from the normal VODKA launcher, uses real saves and requires **VISE Runner 0.9.8**. Only `scripts/gallery30_play.luau` changed from V2.6 Beta (the other 529 payload files are identical); the installer upgrades V2.6 Beta and the unpublished V2.6 hotfix16 test build in place, and the uninstaller also removes those old play scripts. V2.7 adds registration at all 32 "Pay 'n' Spray & Auto Shops" by interior ID (Mud Club Auto Repair uses a 12 m fallback), tracker/ownership cleanup only on registration-key press, auto-return of the previous out-car on the next confirmed registration, sold/lost detection with stale-stolen re-own on reload, duplicate-car sweeping near the gate, full `SET_VEHICLE_FIXED` repair on return, soft light checks and the phone "outside" badge throughout pickup. Tested in-game on 2026-12-24/25, not exhaustively: see §5 for scope and limits (~30 fps in-gallery draw cost, lights may add GPU cost, ~75 ms first phone open, RAM pressure, not all 32 shops visited). Back up your save and `VODKA\scripts\.data\gallery30_play.json`; hashes are in `Gallery30-SHA256.txt` and `files.sha256`.
