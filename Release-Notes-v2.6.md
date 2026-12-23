# Gallery 30 私人汽车展览馆 · V2.6 Beta（共用版）发布说明

**王先生制作** ｜ Windows 64 位 ｜ GTA VI 1.0.2.1 离线单人 ｜ VODKA 0.9.1 ｜ VISE Runner 0.9.8

> **发布状态：Beta。** V2.6 的脚本经过静态审查、按审查意见修复并复测；但仍只做了静态检查，**尚未在真实游戏中完成整局实机验证**（游戏未启动）。安装器已在独立沙盒与验证用 VODKA 目录通过检查/安装/复查，但 GUI 窗口未实际点击。尝鲜前请先备份。

V2.6 是 Gallery30 的 **共用版**：不再自带独立的 `Gallery30.exe`、私有运行时和存档副本，而是直接安装进你正在用的 VODKA 目录，从原来的 VODKA 启动器进入 PLAYER，与真实存档、VISE 0.9.8 和已启用的其他 MOD 一起运行。

**玩法与 V2.5.7 保持一致**：30 个独立展位（L01–L15、R01–R15，左右各 15 席）、手机 GALLERY、全款或 12 期购馆、大围栏喷漆室独立登记、叫车与换车、回馆整备。本版不是玩法大版本，改动集中在安装方式、加载方式与前置要求。

---

## 与 V2.5.7 相比有什么变化

### 1. 不再独立运行：装进真实 VODKA，用原版启动器

| | V2.5.7 独立版 | V2.6 共用版 |
| --- | --- | --- |
| 安装位置 | 单独的 `Gallery30\` 目录 | 直接进入真实 VODKA：`scripts\` 与 `mods\stream\Gallery30\` |
| 启动入口 | 专用 `Gallery30.exe` | 原来的 VODKA 启动器（`vodka.exe` / 你平时的入口） |
| 存档 | 私有副本，首次询问是否复制，之后不互通 | 直接使用真实 VODKA 的存档，没有复制提示 |
| 其他 MOD | 独立目录，不加载原目录 MOD | 与其他已启用 MOD、VISE 脚本一起加载 |
| VISE | 独立运行时自带 | 使用 VODKA 里安装的 **VISE Runner 0.9.8** |
| 过场 | 带独立过场/遮罩程序和辅助进程 | 由 VISE 游戏内界面绘制，不再附带独立过场程序 |

- 安装后**没有单独的 `Gallery30.exe`**，也不再询问是否复制存档。
- 本版会写入真实 VODKA 的 `scripts\`、`mods\stream\Gallery30\`，但**不改 `vise.ini`**，也不会停用或删除其他 MOD。
- 旧独立版的私有存档副本（旧 `Gallery30\runtime\data`）**不会被 V2.6 读取**。

### 2. VISE Runner 0.9.8 从“配套环境”变成硬性前置

- 购馆与分期调用 VISE 0.9.8 的银行接口（`VISE::_BANK_DEBIT`）。bundle 不是 0.9.8 时，安装器会直接拒绝，并提示“请先安装 VISE Runner 0.9.8。展馆购馆和分期需要该版的银行接口。”
- 安装器还会检查 VISE 0.9.8 的 13 个关键文件是否齐全（`vise-bundle.json`、`vise_core.dll`、`xinput1_4.dll`、`ViceHook.dll`、`plugins/vise-luau.asi`、`plugins/vise-vfs.asi`、`plugins/vise-textures.asi`、`scripts/lib/ui_kit_draw.luau`、`ui_kit_font.luau`、`ui_kit_atlas.png`、`game_ui.luau`、`prompt_helpers.luau`、`list_menu_helpers.luau`）。但 `ui_kit_draw` / `game_ui` 还 require 其他库，**必须安装完整 VISE 发行包（`scripts\lib` 全量）**——只拷 5 个脚本或删 lib 会导致脚本加载失败。
- 若 `vise.ini` 写有 `max_scripts`：需不小于「`scripts\` 顶层、文件名不以 `gallery30_` 开头的 `.luau` 数量 + 3」。若写有 `max_source_bytes`：需不小于 `262144`（新主脚本 `gallery30_play.luau` 为 221702 字节）。未写时，VISE 0.9.8 的校验器/管理工具按默认 `262144` 处理，但随包 schema 的 `[luau]` 段写的是 `65536`，运行时真实默认值无法静态确证——**建议在 `vise.ini` 的 `[luau]` 显式写 `max_source_bytes = 524288` 与 `max_storage_bytes = 131072`**（本次验证环境已这样配置；`max_source_bytes` 旧版同值）。**安装器不会帮你改 `vise.ini`**，也不检查 `max_storage_bytes`。
- 下载：<https://github.com/letilav0/VISE/releases/tag/v0.9.8>，选 `VISE-Runner-Bundle-0.9.8-windows-x64.zip`。

### 3. 展馆场景改为在真实 VODKA 里就地搭建

- 展馆模型资源随包放到 `mods\stream\Gallery30\`（57 组 `pg*.zdr` / `pg*.ztyp`）。进入 PLAYER 并稳定加载约 4 秒后，主脚本会在地图上的展馆坐标原地摆放大厅、灯光棚位和 51 组展位组件；附近已有同型号物件时会复用并归位，否则通过 VISE 创建。
- 进入 PLAYER 后很快（通常约 1 秒内）手机里就会出现 GALLERY；展馆场景约 5–10 秒搭好，场景模型全部就绪后展馆灯光才会启用。刚进游戏时马上打开 GALLERY，馆主可能短暂看到空列表，稍后会自动刷新。若 57 个模型中有没挂上的：**GALLERY、购馆/还款仍可用，但灯光与入馆不可用**，约 24 秒提示一次「展馆资源未就绪，请检查 VISE 与 mods/stream/Gallery30」（日志 `[G260] waiting for model …`）；请检查 VISE 与 `mods\stream\Gallery30` 后重启 VODKA，只重启不一定能解决文件缺失。
- 如果上次会话在存车、借出或归还中途退出，启动后手机会显示「待恢复冲突」页并暂停存取；按页面提示查看日志、处理后重启。请保留 `scripts\.data\gallery30_play.json` 与 `vise.log` 并反馈，**不要删除记录文件**。
- 这一步与“先开到展馆附近”无关：进入 PLAYER 后脚本就会开始搭建场景，不需要靠近展馆才触发。
- 文字 HUD（载入进度、`Drive to confirm`、归还距离、报错等）已恢复：text-only `on_hud` 注册不再以 `vise.ui.available()` 为前提，只要 VISE 提供 `on_hud` 就尝试注册；能否实际显示仍取决于 overlay/帧生成模式（帧生成安全模式下可能看不到，以实机为准），此时以手机提示条、门/车顶的按键圆环为准。

### 4. 卷帘门过场改由游戏内 VISE 界面绘制

- 进馆（REVEAL）和离馆（EXIT）两段卷帘门过场改用 VISE 的游戏内界面绘制：设计为读取 `scripts\g30_shutter221\` 下的 192 帧 JPG 序列（24 fps，约 8 秒）与两段 WAV，不再依赖外部过场窗口或 HUD 插件，也不再有 `ShutterMask.exe`。**但 VISE 0.9.8 现有 `picture_load` 用例都是 PNG，JPG 能否加载未实机验证**：若不支持，会退回动画卷帘与标志，192 帧实拍序列看不到，但遮盖与进出仍能完成（以实机为准）。
- 若游戏内绘制后端不可用或绘制报错，脚本会在帧结束后再次检查后端并标记失败，判定未遮盖，进门/出门将在约 2.5 秒后取消（沿用旧版保护逻辑；低帧率同帧切换后端的竞态已按审查 R2 追加检查）。个别图片帧加载失败但卷帘仍绘出时，仍可能被视为已遮盖；遮挡是否足够未实机验证。
- 过场期间灯光会暂时关闭，结束后恢复；过场画面由 VISE 游戏内界面盖在最上层。
- 过场每帧释放旧图并加载新图（24 张 1280×720 JPG/秒，在脚本线程解码），可能造成瞬时卡顿；未实机验证。

### 5. 安装器重做：检查、冲突保护、受保护的卸载

- 仍是 `Gallery30-Setup.exe`，窗口标题为 **Gallery 30   /   V2.6 Beta**，主标题为 **GALLERY 30   /   展馆共用版**；程序集版本 `2.6.0.0`，未签名。
- 界面只有「检查并安装」「卸载此版本」两个动作；选中 `vodka.exe` 即可，无需选子目录。
- 安装包共 **530 个文件**（5 个 Luau 脚本 + 525 个资源：57 `.zdr`、57 `.ztyp`、384 张过场/界面 JPG、17 张 PNG、10 段 WAV），逐文件校验 SHA-256。
- **停装保护**：缺少 VISE 0.9.8 文件或版本不对、`vise.ini` 上限不足、存在旧展馆脚本、同名但内容不同、目标位置被同名**文件夹**占住、`mods\stream` 下出现 Gallery30 之外的同名流式模型，都会报错停止，不写入。
- **不覆盖**：同名且哈希完全一致的文件会跳过（可安全重复运行）；同名但内容不同（包括你改过的文件）或同名文件夹占位会显示完整路径并停止安装，需要先备份并移走冲突文件。
- **回滚**：安装中途写入或校验失败（可捕获的异常）时，删除本次新写入的文件与本次新建的空目录，并保留安装前已有的文件。强杀进程/断电不在保护范围，重跑时残留的半截文件会被当作同名冲突提示，移走后重装即可。
- **卸载保护**：只删除与内置清单 SHA-256 完全一致的本版文件，并清理变空的展馆目录；被修改过的文件保留并报告数量（其所在目录也保留）；存档、`scripts\.data` 里的展馆记录、其他 MOD 和 VISE 文件都不动。
- 命令行：`Gallery30-Setup.exe --check "<VODKA 目录>"` 只读自检，退出码 `0` 通过、`1` 未通过（GUI 程序，不弹窗、无控制台输出）；`--install "<VODKA 目录>"` 可执行无界面安装，失败时仅返回退出码 `1`。**没有 `--uninstall`，卸载只能走图形界面。**
- 安装器不联网下载前置，不附带游戏/VODKA/VISE/存档，也不会自动备份。

### 6. 数据位置：不再在 `Gallery30\runtime`，改为 VISE 存储

- 购馆、分期、藏车和叫车冷却改由主脚本通过 `vise.storage` 写入真实 VODKA 的 `scripts\.data\gallery30_play.json`（VISE 0.9.8 按脚本隔离的 JSON KV 存储；`gallery30_play.luau` → `gallery30_play.json`）。**它不在游戏存档里**，也不与其他 MOD 的键混用，但同处 `scripts\.data` 目录。
- 记录键沿用旧版（`g30:meta`、`g30:tx`、`g30:slot:city:L01`…`R15`、`g30:deposit`、`g30:contract250`、`g30:nextCall`、`city_loan_v240` 等）。脚本改名后，VISE 存储文件名也随之改变，**旧独立版的数据不会被自动读取或合并**。旧记录是纯 JSON 键值文件、键名与 V2.6 相同——关闭游戏并备份后，可尝试把旧 `play240.json` 复制并改名为 `VODKA\scripts\.data\gallery30_play.json`（目标不存在时）；**未实机验证**，失败请移走新文件恢复空馆，不要删除旧文件（详见升级警告 #2）。
- 容量由 VISE `max_storage_bytes` 决定（默认 64 KiB，可调 4 KiB–1 MiB；本次验证环境已设为 131072）。脚本注释写明“两馆前需要 ≥ 131072”；单馆 30 席是否总能装进默认 64 KiB，本次未实测（工作区旧版 30 车种子数据约 49 KB，仅供参考，不等同实际写入体积）。若记录接近上限，登记、购馆或归还可能写入失败。安装器目前**不检查**这一项，建议按上面的值显式设置。

---

## 保持不变：V2.5.7 的玩法

- **展馆**：30 个独立展位，左 15（L01–L15）、右 15（R01–R15），分段开灯与音效，卷帘门进馆/离馆过场，工作台和陈列柜等装修资源沿用。
- **手机 GALLERY**：购馆、查看中文车名与车辆状态、馆外叫车/换车；叫车页带二次确认。
- **购馆与分期**：全款 `$1,888,888`，或零首付 12 期，每 7 个游戏日从银行自动扣款一次，首期 `$157,407`（末期 `$157,408`，中间各期按 `floor(总价×期数/12)` 差额扣款，为 `$157,407` 或 `$157,408`）。余额不足即逾期：入馆与叫车暂停，藏车保留；在 APP「从银行补缴本期」，补齐后自动恢复。付清 12 期或全款后不再扣款。
  - **临时扣款失败不会卡账单**：银行接口暂时不可用（例如刚进游戏库存未就绪）时，本次办理自动取消并提示「暂时无法办理，请核对账单」，不扣款、不写待核对，稍后再试即可。只有在极少数「扣款结果异常」或「扣款后记录写入失败」时才可能出现「账单待核对」/「付款记录异常」；该状态不是逾期，APP 里没有恢复入口，请保留记录与 `vise.log` 反馈。只有「逾期」状态有 APP 补缴入口。
- **喷漆室独立登记**：在大围栏喷漆室停稳，长按 **G**（Xbox **RS** / PS **R3**）约 0.8 秒；测试版免费。登记后车仍由你驾驶，APP 显示「馆外」，原位预留，不会在馆内重复摆一辆。请使用未在原版登记、没有战利品的空车；不要再点原版登记。
- **进出与驾驶**：门口步行进出、坐进驾驶位后出馆、把车开回门口停稳归还，均长按 **E**（Xbox **A** / PS **×**）约 0.8 秒；上/下车仍用原版 **F** / **Y** / **△**。
- **叫车与换车**：在馆外下车，在附近有安全空位的道路上通过 GALLERY 叫车（选中车辆 → A/Enter → 再次确认）。上次派车满 60 秒后才可再叫；旧车仍在馆外时，需先离开驾驶位、让乘客下车并把旧车停稳，确认换车后旧车自动回馆、新车送到附近道路。
- **回馆整备**：归还或换车回馆时恢复车身、发动机、油箱健康度，清理车身/内饰污垢与泥浆，修复爆胎，尽量保留改装。
- **一次只保留一辆馆外车**；建议退出前先归还展车。

---

## 适用环境

| 项目 | 要求 |
| --- | --- |
| 系统 | Windows 64 位 |
| 游戏 | GTA VI **1.0.2.1**，离线单人 |
| 启动器 | VODKA **0.9.1** |
| 脚本宿主 | **VISE Runner 0.9.8**（必需，安装器会校验 `vise-bundle.json` 的版本） |
| 其他 | AllGarages99 **不是**前置；安装器不捆绑、不下载前置 |

其他 VODKA / VISE / 游戏版本暂未验证。

---

## 安装

1. 关闭游戏。备份你的存档，以及 VODKA 的 `scripts\`、`mods\stream\`（稳妥起见整个 VODKA 目录）。
2. 确认 VODKA 能正常进入 PLAYER；VODKA 目录含 `vodka.exe`、`game-dir.txt`；VISE 为完整的 0.9.8（`scripts\lib` 全量，不要只保留 5 个脚本）。
3. 选一种：
   - **图形版**：运行 `Gallery30-Setup.exe` → 点「浏览…」选中 `vodka.exe` →「检查并安装」→ 弹窗显示「操作完成」。
   - **手动版**：把 `Gallery30-Manual.zip` 里的 `scripts\` 和 `mods\` 两个文件夹直接解压到 VODKA 根目录（合并目录、保留层级）。`Gallery30-Docs\` 是文档与校验表，可留可删。**压缩包内没有单独的 `Gallery30` 文件夹，不要解压进旧 `Gallery30\` 目录。**
4. 安装完成后从原来的 VODKA 启动器进入 PLAYER。没有 `Gallery30.exe`，也不会询问是否复制存档。
5. 进入 PLAYER 后很快手机里出现 GALLERY（展馆场景约 5–10 秒搭好；刚进游戏时列表可能短暂为空，稍后自动刷新）；打开 GALLERY 购馆（未购馆不能入馆）；若显示「待恢复冲突」，按手机页面提示处理并保留记录；接着按以前的流程在大围栏喷漆室登记第一辆车、开到展馆门口停稳归还。

手动安装不会检查版本与冲突；可先用发布包里的 `Gallery30-Setup.exe --check "D:\Vodka"` 做只读自检（路径换成你的 VODKA 目录），或用图形版做一次检查。

---

## 升级警告（从 V2.5.7 独立版或更早版本）

1. **不要覆盖旧独立版目录**：把 V2.6 装进旧 `Gallery30\` 文件夹（或把新压缩包解压进旧目录）都不会得到共用版。请对真实 `vodka.exe` 所在目录操作。
2. **旧版展馆进度不会自动迁移**：旧独立版的私有存档、馆藏、分期记录不会被读取；V2.6 使用真实 VODKA 存档，展馆从空馆开始，需要重新购馆、重新登记。旧独立版的展馆记录在 `Gallery30\runtime\scripts\.data\play240.json`（以旧目录实际为准），V2.6 的是 `VODKA\scripts\.data\gallery30_play.json`。两者键名相同、都是纯 JSON 键值文件，但 VISE 按脚本名分文件，脚本没有迁移代码。**进阶手工迁移（未实机验证）**：关闭游戏并备份后，把旧 `play240.json` 复制并改名为 `VODKA\scripts\.data\gallery30_play.json`（仅当目标文件不存在时），再启动游戏核对馆藏；若异常，移走新文件即可回到空馆，别删旧文件。旧目录请原样保留作备份。
3. **先移走旧展馆脚本**：`VODKA\scripts\play240.luau`、`gallery230.luau`、`shutter_visible221.luau` 任意一个存在，安装器都会拒绝安装。备份后移走即可。
4. **同名冲突会停装**：包括旧版残留、其他 MOD 同名文件和你改过的文件。安装器会列路径；备份并移走后再装。不要用旧 V2.5.7 的 `Gallery30-Setup.exe` 来装/升级 V2.6（旧安装器会装独立版），请确认新安装器标题栏是「Gallery 30   /   V2.6 Beta」。
5. **手动包布局变了**：旧手动包是 `Gallery30\` 整个文件夹；V2.6 手动包直接是 `scripts\` 与 `mods\stream\Gallery30\`。不要沿用旧解压习惯。
6. **`mods\stream` 同名流式模型**：Gallery30 目录之外若已有同名 `pg*.zdr` / `pg*.ztyp`（例如旧版资源残留或被其他包放到别处），安装器会停止并提示冲突。先备份并处理。
7. **VISE 0.9.8 与配置**：先升级到 0.9.8 并确认原版可进 PLAYER。若 `vise.ini` 的 `max_scripts` / `max_source_bytes` 低于检查值，按弹窗提示调高或移除对应项。
8. **旧目录只是备份，不是 V2.6 的数据源**：旧 `Gallery30\` 与 `Gallery30.exe` 保留下来可作为旧版备份；V2.6 不会使用它，也不会把其中的存档、馆藏带入 V2.6。
9. **装过更早 V2.6 测试构建的**：请重新运行最终版 `Gallery30-Setup.exe`。安装器不会覆盖同名旧文件——请先用新版安装器「卸载此版本」卸载旧测试版（或按同名冲突提示备份并移走列出的文件），再安装最终版。

---

## 已知限制与 Beta 注意事项

**本次验证范围**

- V2.6 的 5 个 Luau 脚本经过静态审查与补丁落地复核（`reviews\static-review.md`、`patches-applied-verification.md`），已修复 H1/H3/M1/L1，并按复核 R2/R3 追加微补丁（cut 在帧结束后复查后端；on_hud 去掉 `available()` 门）；**只做了静态检查，没有实机运行**：最终重建后 Luau 0.751 编译 5/5、VISE 0.9.8 校验器 0 errors / 2 warnings。场景就地搭建、进离馆过场、灯光/手机时序、银行扣款、共享存档与多 MOD 共存均**未在游戏中验证**。
- 最终安装器已在独立新沙盒与验证用 VODKA 目录（更新 2 个改动文件后）通过 `--check` / `--install` / 复查 `--check`（退出码均为 0）；`vise-manage doctor` 为 0 errors / 27 ok / 5 warnings（AllGarages99 是普通 ASI、vise.ini 被显式写入 limits、3 条旧日志警告）。**GUI 窗口/按钮未被实际点击**（测试走 CLI 与同一套 `Run` 逻辑，游戏未启动）；**游戏内流程仍未实机验证**。实际结果以你的环境为准，请核对发布页的 SHA-256。
- 过场、场景、地图标记等都依赖 VISE 0.9.8 的对应接口。**场景模型未全部就绪时**：手机 GALLERY、购馆/还款仍可用，但灯光与入馆不可用，地图标记也不会出现（在场景门禁之后才创建；约 24 秒提示一次「展馆资源未就绪…」，日志 `[G260] waiting for model …`）；只重启不一定能解决，请先核对 `mods\stream\Gallery30` 与 VISE。过场若绘制后端不可用会取消进出；若 `picture_load` 不支持 JPG，则退回卷帘动画（见 §4）。
- **待恢复冲突**：若上次会话在存车/借出/归还中途退出，手机 GALLERY 会显示「待恢复冲突」并暂停存取；按手机页面提示查看日志、处理后重启。请保留 `scripts\.data\gallery30_play.json` 与 `vise.log` 并反馈，不要删除记录文件。

**共用版新增的注意点**

- 必须 VISE Runner 0.9.8；其他版本未验证，且购馆/分期会直接不可用。
- 旧脚本、同名文件、重复流式模型会阻止安装；安装器不会覆盖或自动清理冲突。
- 展馆记录在 `VODKA\scripts\.data\gallery30_play.json`，不在游戏存档里；容量由 VISE `max_storage_bytes` 决定（默认 64 KiB；**本次验证环境已设为 131072**）。若沿用默认 64 KiB，接近满馆时可能写入失败；建议在 `vise.ini` 的 `[luau]` 显式设 `max_storage_bytes = 131072`（安装器不检查、未实机验证）。
- 卸载只走图形界面；只删清单一致的文件，并清理变空的展馆目录。被改过的文件（及其目录）、`Gallery30-Docs`（手动解压时）、`scripts\.data\gallery30_play.json` 会留下；重装会读回旧记录。
- 其他 MOD（例如 AllGarages99、语音导航等）未逐一做共存测试。遇到异常请先停用其他脚本/MOD 再排查。
- 安装器已知限制：可捕获的异常会回滚文件并清理本次新建空目录，但强杀进程/断电不在保护范围；重跑时残留的半截文件会按同名冲突提示，移走后重装即可。`--check` / `--install` 只返回退出码，不弹窗、无控制台输出。
- 如果主控制器脚本出错，手机 GALLERY 和展馆灯光将无法启用；需正常退出并重启 VODKA 恢复。若仍出现「账单待核对」/「付款记录异常」，脚本内没有恢复入口，请保留 `scripts\.data\gallery30_play.json` 与 `vise.log` 后反馈。
- **启动/存储检查失败没有游戏内提示**：若 `boot_error`、`storage_*`（含存储被判定为 blocked）、`catalog`、`export_fleet` 等主控制器启动错误发生，手机 GALLERY 与 HUD 都不会出现/显示文字，游戏内可能完全没有提示，只有 `vise.log` 的 `BLOCKED` / `WARN` / `ERROR` 行。若等待约 30 秒后仍无 GALLERY 图标，请先查看日志，并保留 `scripts\.data\gallery30_play.json` 与备份后反馈。
- **馆内游戏时钟**：在展馆内时，灯光脚本会暂停游戏时钟、把时间设为 0:00 并覆盖曝光，离馆后恢复；依赖游戏时钟的其他 MOD/玩法可能受影响，购馆分期的 7 个游戏日也不会在馆内推进。
- **未加固项（未实机验证）**：过场后对 57 件场景模型的复核最坏约 28–30 秒（每 0.5 秒查 2 件），期间若模型被引擎回收，可能短暂出现无模型大厅或灯光仍亮；过场 24 张 JPG/秒在脚本线程解码可能瞬时卡顿。

**沿用 V2.5.7 的玩法限制**

- 登记行只为大围栏喷漆室定位，非原生菜单；其他喷漆室、不同屏幕比例/分辨率可能不适用；切到其他子页时避免按登记键。
- 原版归属识别存在漏判，无法保证与飞车兄弟等系统排重；不要用已登记的车辆或带战利品的车辆测试。
- 一次只支持一辆馆外车；换车需旧车停稳、乘客下车并等满 60 秒冷却。
- 回馆整备不保证恢复所有破损外观；严重变形、脱落件和特殊车型未实测。
- 未实测所有分辨率、完整分期周期与全部 30 车组合；30 席满载性能与长时间稳定性未在共用版复测。
- 早期保存的 `lab20_snapshot` / `city_loan_v220` 旧键仍有一次性的兼容读取，但仅限同一个 VISE 存储文件内；不适用于旧的独立版数据。

---

## 卸载与回滚

- **卸载**：关闭游戏 → 运行 `Gallery30-Setup.exe` → 选中同一个 `vodka.exe` →「卸载此版本」→ 确认。只删除与清单完全一致的展馆文件，并清理变空的展馆目录；修改过的文件保留并给出数量（其所在目录也保留）；存档、馆藏记录、其他 MOD 与 VISE 文件保留。没有卸载命令行。
- **手动清理**：可删除 `scripts\gallery30_*.luau`、`scripts\lib\gallery30_*.luau`、`scripts\g30_phone233\`、`scripts\g30_shutter221\`、`scripts\g30_relay19\`、`mods\stream\Gallery30\` 及 `Gallery30-Docs\`。保留 `scripts\.data\gallery30_play.json` 即可保留馆藏。
- **回滚**：先卸载 V2.6，再恢复安装前备份的 VODKA 目录（`scripts\`、`mods\stream\`、`scripts\.data\`、`vise.ini` 等）。仅卸载脚本不会恢复 `vise.ini`（安装器本来也不改它）。
- 卸载/覆盖前请先备份 `scripts\.data\gallery30_play.json`；删除它等于清空购馆、分期与藏车记录。

---

## 排查与反馈

- 反馈请附：游戏版本、VODKA 版本、VISE 版本（应为 0.9.8）、车型、具体步骤、出现的提示，以及 VODKA 目录下 `vise.log` 中相关片段（可搜 `[G30]`、`[G260]`、`[CUT221]`、`[G233]`、`[G221]`、`[G216]`、`ERROR`、`BLOCKED`）。
- 安装器问题请附弹窗原文或完整路径；手动安装问题请附 `scripts\` 与 `mods\stream\` 文件清单。
- 反馈前请遮盖用户名、本机路径与账户信息。

---

## English summary

**Gallery 30 V2.6 Beta — shared edition.** Instead of its own `Gallery30.exe`, private runtime and save copy, V2.6 installs directly into the real VODKA folder (`scripts\` + `mods\stream\Gallery30\`) and launches through the normal VODKA launcher. It uses your real VODKA saves, runs alongside other enabled MODs, and requires **VISE Runner 0.9.8** (the bank API is required for buying the gallery and paying instalments).

Gameplay is unchanged from V2.5.7: 30 bays, the phone GALLERY app, $1,888,888 outright or 12 zero-down instalments every 7 in-game days, the independent spray-shop registration, car call/swap with a 60-second cooldown, and return reconditioning. The gallery scene is now mounted in place by the script, and the shutter cutscenes are drawn in-game through VISE UI instead of a helper executable. A boot-time recovery conflict is shown in the GALLERY app; transient bank-API failures are rolled back instead of trapping the contract in "pending"; a text HUD is restored when VISE `on_hud` is drawable.

Upgrade warnings: the installer refuses old gallery scripts (`play240.luau`, `gallery230.luau`, `shutter_visible221.luau`), same-name files with different content (including a directory occupying a file path), and duplicate streamed models. Old standalone saves, garage records and keys are **not migrated**; V2.6 starts with an empty gallery in the real VODKA profile. Old records live in `Gallery30\runtime\scripts\.data\play240.json`; V2.6 reads `VODKA\scripts\.data\gallery30_play.json`. An advanced manual copy/rename is plausible (same keys, plain JSON) but **not live-tested**; back up first and keep the old file. Gallery data is stored at `VODKA\scripts\.data\gallery30_play.json` (VISE per-script store), not inside the game save. The GUI uninstaller only removes manifest-matching files and emptied Gallery30 directories, keeps modified files, saves, gallery data and other MODs; there is no `--uninstall` CLI. If you installed an earlier V2.6 test build, uninstall it first or move the conflicting files before installing the final build.

**Beta caveat:** script changes have only been statically reviewed; the edition has **not been play-tested in-game**. Back up your saves and VODKA folder first.
