-- garage_vehicle.luau — PoseGarage 车辆快照 / 克隆 / 外观恢复（VISE 0.9.0 Luau, GTA VI 1.0.2.1）
-- 约定：不注册 on_tick、不用 os/io/print；所有 native 都 pcall；由主脚本在 on_tick 里调用本模块。
-- 快照是纯 table（string/number/bool/数组），可 JSON / vise.storage；读不到的写进 snapshot.unavailable / job.warnings。
-- 用法（文件放 scripts/lib/garage_vehicle.luau）：
--   local Vehicle = require("garage_vehicle")
--   local snap, err = Vehicle.capture(veh)                      -- 同步 -> snapshot | nil, err
--   local job = Vehicle.spawn(snap, x, y, z, heading_rad, opts) -- 异步；返回 job，handle 稍后写入 job.handle
--   -- 每个 on_tick: Vehicle.update(dt)；job.done and job.ok 后用 job.handle；apply_snapshot(veh, snap) 同理
--   Vehicle.release(veh) / Vehicle.cancel(job) / Vehicle.release_all()
-- spawn 为何不直接返回 handle：VISE::_CREATE_VEHICLE 只入创建队列（1 接收 / 0 忙 / -1 拒绝），无 handle；
-- 本模块用 VEHICLE::GET_CLOSEST_VEHICLE 在生成点附近轮询：候选须 != 生成前基线车、未被跟踪、型号一致，
-- 且 DOES_ENTITY_EXIST / IS_ENTITY_A_VEHICLE / 坐标在半径内，才认领。附近原有同型号车时可能 locate_timeout（不认错车）。

local V = {}

V.SCHEMA = "posegarage.vehicle_snapshot.v1"
V.VERSION = "0.1.0"
V.BUILD = "1.0.2.1"

-- 常量：RE 核实的 1.0.2.1 槽位 / 灯组 / 车牌类型

-- 油漆槽（VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE 的 slotHash；vise.joaat 小写名正好等于这些值）
local PAINT_SLOTS = {
    primary = 0xFDB508CB,     -- PAINT1_COLOUR
    secondary = 0x96853611,   -- PAINT2_COLOUR
    pearlescent = 0x32A87BF6, -- 与 PAINT1 配对的次级/珠光/强调漆槽（RE 未命名，0x035E17DD 引用）
    tertiary = 0x5A3D8325,    -- PAINT3_COLOUR
}
local PAINT_KEYS = { "primary", "secondary", "pearlescent", "tertiary" }
V.PAINT_SLOTS = PAINT_SLOTS

-- 已破解名字的 mod 槽位（vise.joaat(名字) 可复算）。其余槽位显示为 SLOT_xxxxxxxx。
local KNOWN_SLOTS = {
    [0xFDB508CB] = "PAINT1_COLOUR",
    [0x96853611] = "PAINT2_COLOUR",
    [0x5A3D8325] = "PAINT3_COLOUR",
    [0x32A87BF6] = "PAINT_SECONDARY", -- 未命名：与 primary 配对的珠光/强调漆槽
    [0xD418625E] = "CHASSIS",
    [0xDAF5042E] = "UTILITY",
    [0x232D2B5F] = "PROPSET_EXTERIOR",
    [0xAC89920D] = "PROPSET_INTERIOR",
    [0x9E7C10CF] = "INTERIOR_PROPSET",
    [0x216993EA] = "INTERIOR",
    [0xD628C6AD] = "INTERIOR_ACCESSORIES",
    [0xF225A922] = "CARGO",
    [0xBC96A7E5] = "ROOF",
    [0xA67FA144] = "CONVERTIBLE_ROOF",
    [0xCF237743] = "BOOST",
    [0x8C570222] = "TRACKER",
    [0xAD04B881] = "UNNAMED_AD04B881",
    [0x8DE64860] = "UNNAMED_8DE64860",
    [0x138DFF3F] = "UNNAMED_138DFF3F",
    [0x6DE8311A] = "UNNAMED_6DE8311A",
    [0xE68E11F7] = "UNNAMED_E68E11F7",
    [0x2FBB0D9A] = "UNNAMED_2FBB0D9A",
    [0xA352D2D2] = "UNNAMED_A352D2D2",
}
local SLOT = {}
for hash, name in pairs(KNOWN_SLOTS) do
    SLOT[name] = hash
end
V.SLOT = SLOT
V.SLOT_NAMES = KNOWN_SLOTS

V.PLATE_TYPE_NAMES = {
    [0] = "front_and_back",
    [1] = "front",
    [2] = "back",
    [3] = "none",
}

-- 仅作展示参考：按 GTA V 的顺序推断，GTA VI 不保证相同；快照里以 class_id 为准。
V.VEHICLE_CLASS_NAMES = {
    [0] = "compacts", [1] = "sedans", [2] = "suvs", [3] = "coupes", [4] = "muscle",
    [5] = "sports_classics", [6] = "sports", [7] = "super", [8] = "motorcycles",
    [9] = "offroad", [10] = "industrial", [11] = "utility", [12] = "vans", [13] = "cycles",
    [14] = "boats", [15] = "helicopters", [16] = "planes", [17] = "service",
    [18] = "emergency", [19] = "military", [20] = "commercial", [21] = "trains",
}

local ROOF_STATE_NAMES = { [0] = "raised", [1] = "lowering", [2] = "lowered", [3] = "raising" }

-- 1.0.2.1 启动时注册的 21 个灯光组 hash（vehicle-paints-cosmetics-1.0.2.1.md §5.2）。
-- volatile = 刹车/转向灯：只记录状态，不参与静态展示的恢复。
local LIGHT_GROUPS = {
    { hash = 0xC6A2C4F2, name = "headlights" },
    { hash = 0xE3A0BAC9, name = "fullbeam" },
    { hash = 0x3EDD8F5C, name = "aux_drl" },
    { hash = 0xBD3F844B, name = "interior" },
    { hash = 0x6D5BC0DC, name = "brake", volatile = true },
    { hash = 0xE91D4563, name = "indicator_left", volatile = true },
    { hash = 0xF9C8D7FC, name = "indicator_right", volatile = true },
    { hash = 0x5D24F2B3, name = "taxi" },
    { hash = 0x45497C0D, name = "group_45497C0D" },
    { hash = 0x82C20DEF, name = "group_82C20DEF" },
    { hash = 0x964DEABD, name = "group_964DEABD" },
    { hash = 0x557DF5F6, name = "group_557DF5F6" },
    { hash = 0x6AD8E078, name = "group_6AD8E078" },
    { hash = 0xC933E605, name = "group_C933E605" },
    { hash = 0x9A7EC23C, name = "group_9A7EC23C" },
    { hash = 0x7D431096, name = "group_7D431096" },
    { hash = 0x46772250, name = "group_46772250" },
    { hash = 0x2A4E5201, name = "group_2A4E5201" },
    { hash = 0xA9C5BA9E, name = "group_A9C5BA9E" },
    { hash = 0xE8752627, name = "group_E8752627" },
    { hash = 0x3C4FC2DA, name = "group_3C4FC2DA" },
}
V.LIGHT_GROUPS = LIGHT_GROUPS

local DEFAULT_OPTS = {
    mode = "full",              -- "full" = 外观+灯态+车况；"appearance" = 仅 mod items/油漆；"paint" = 只补油漆槽
    freeze = true,              -- spawn 后 FREEZE_ENTITY_POSITION(true)
    place_on_ground = true,     -- spawn 后 SET_VEHICLE_ON_GROUND_PROPERLY + 重新对齐 heading
    timeout = 35.0,             -- spawn 总超时（秒）
    model_timeout = 12.0,       -- REQUEST_MODEL -> HAS_MODEL_LOADED 超时
    locate_timeout = 10.0,      -- 提交创建 -> 认领 handle 超时
    apply_timeout = 4.0,        -- mod 装载验证超时
    locate_radius = 14.0,       -- GET_CLOSEST_VEHICLE 搜索半径
    settle_ticks = 4,           -- 认领后等几个 tick 让游戏默认 mod 落定（VISE 菜单同样等 4 tick）
    keep_model_loaded = false,
    delete_on_fail = true,      -- spawn 失败时删除已认领但未完成的车辆
    queue = true,               -- 允许排队（同一时刻只跑一个 spawn，避免认领互相干扰）
    merge = false,              -- apply 时 true = 不删除快照之外的现有 mod
    lights = true,              -- full 模式是否恢复灯光组
    condition = true,           -- full 模式是否恢复车况
    tyres = true,               -- full 模式是否恢复爆胎
    on_done = nil,              -- function(job)，作业结束时在 tick 线程里调用
}
V.DEFAULT_OPTS = DEFAULT_OPTS

-- 已知的 1.0.2.1 能力边界（会写进 snapshot.unavailable，不假装）
V.LIMITATIONS = {
    "paint.name: 1.0.2.1 无脚本可用的油漆名目录；记录 mod item hash + RGB",
    "window_tint_level: _GET_VEHICLE_WINDOW_TINT 只返回 1/-1（是否贴膜）；等级/颜色是 mod item，随 mods 记录",
    "wheel_type / wheel_colour: 经典 SET/GET_VEHICLE_WHEEL_TYPE 已移除；轮毂/轮毂色是 mod item，随 mods 记录",
    "livery: 经典 SET/GET_VEHICLE_LIVERY 已移除；涂装是 mod item，随 mods 记录",
    "neon / xenon / tyre_smoke: 经典 setter 已移除；分别是 mod item（+ 灯光组），随 mods / lights 记录",
    "extras: SET_VEHICLE_EXTRA 已移除，IS_VEHICLE_EXTRA_TURNED_ON 实为车门检查；外观附件是 PROPSET_EXTERIOR / PROPSET_INTERIOR / UTILITY / CARGO / ROOF / CONVERTIBLE_ROOF 等 mod item，随 mods 记录",
    "plate.text: 无 GET/SET_VEHICLE_NUMBER_PLATE_TEXT native；文字在 CPlateData 内存（Lua 读不到/写不了）→ 不读不写",
    "plate.style_item: 样式是已装 mod item（trait 0x49），Lua 无法按 trait 分辨具体哪一项；它已在 mods.installed 里，随 mods 一并恢复",
    "interior_colour: 无独立脚本 setter；内饰/仪表台是 mod item",
    "roof_state: GET_CONVERTIBLE_ROOF_STATE 只读记录；本模块不驱动敞篷开合",
}

-- 内置 1.0.2.1 车型名表（329 条，来自 VISE 0.9.0 menu kVehicleCatalog）：只存内部 id 列表，
-- 加载时用 vise.mm3_64(id) 反推 hash -> id；显示名在 capture 时走 GET_DISPLAY_NAME_FROM_VEHICLE_MODEL + VISE::_GET_TEXT_LABEL。
local MODEL_IDS = "emerus,furia,italirsx,ragno,tempesta,thrax,vitello,zorrusso,akane,animus,banshee,carbonizzare,chavosxs,comet7,coquette,coquette4,cypher,drafter,elegy,fr36,futo,grouse,growler,jugular,neon,paragon,penumbra,penumbraff,raiden,schafter3,schafters,spritz,sugoi,sultan,tailgater2,vectre,vstr,wymankitcar,blista2,cheetah2,cometretro,coquette2,infernus2,mambagt,sentinelclassic2,sungrazer,transgressor,bogan,buccaneer,buffalo,buffalo6,chino,devanity,deviant,dominator,dominator7,dominator9,dominatorclassic,gauntlet4,gauntlet5,hermes,hustler,impaler5,impaler6,manana,phoenix,picador,ruiner,slamvan,stallion,stanier55,tulip,tulip2,vamos,vigero3,pmp700,shifter,windsor2,zion2,arcturus,asterope2,clarion,emperor,feroci,intruder,lasso,meritlx,moocher,parkland,primo,stanier,stanierg2,trotter,willard,woodland,aphid,greta,iota,lowline,tao,vivanite,aleutian,allander,astron,baller2,baller8,cavalcade3,dorado,dubsta,granger,granger3600lx,gresleyxt,jubilee,landstalker2,mesa,montagne,montagnexl,patriot3,reblagts,schutzen,toros,xls,bandito,bfinjection4,blast,blazer4,crawler,dominatorbuggy,dzy200,dzy80,hellion,kamacho,marshall,outlaw,rancher,rebel,riata,riataclassic,swamp,verus,wastelander,bison,bison1800,bison3800,bison4,bison900,bobcatxl,caracara4x4,contender,declasse500,ganado,guardiantx2,montagnepu,reclaimer,reclaimerclassic,sandking_4dr,sandkingxt,walton,yosemite,yosemite1500,boxville,burrito,journey,minivan,rumpo,speedo,taco,youga2,yougaxl,alvinov1,avarus,blade500,carbonrs,cliffhanger,double,enduro,esskey,fcr,lectro,manchez,nightblade2,nimbe,pulsebike,sanchez,sfb1000,sovereign107,zombieb,bmx,cruiser,crusher,eboost,erode,lombike,mobilityscooter,scorcher,tribike,wheelchair,airgator,azure,bombora,calder,crake,cretacean,dibnah,dinghy,flatdeck,fortune,hemming,inflatableflamingo,inflatabletowring,jetmax,kayak,lurepredator,marquis,nepa,pontoon,rhode,seacab,seaenchantress,seashark,sedna,shasa,skivvy,speeder700gt,squalo,torlan,voyager,yakuruna,annihilator,buzzard,cargobob,maverick,seasparrow,supervolito,swift,volatus,216cstreamer,airmule,dodo,duster,duster2,jet,jet2,mallard,mammatus,nimbus,shamal,ambulance,ambulance2,coastguard,firetruk2,polmav,riot,apc,brigade,lazer,rhino,ridgway,valkyrie,benson,biff,hauler,mb210,mule,packer,phantom3,stockade,bulldozer,crane,digger,dump,forklift,rubble,telehandler,tiptruck,airbus,bus2,coach,rentalbus,shuttle,airtug,caddy,caddy2,furrowtc2350,golfcarthotrod,muckspreader,ripley,sprayer,spreader,towtruck,tractor2,baletrailer,freighttrailer,graintrailer,quadtrailer,traileradvert,trailerbaggage1,trailerbaggage2,trailerboats1,trailerboats2,trailerboats3,trailerboats4,trailerboats5,trailerbox,trailercar,trailerfood,trailerfuel,trailergenerator,trailergooseneck,trailerjetfuel,trailerlivestock,trailermotorbike,trailers,trailersmall,trailersmoker,trailertip,traileruld1,traileruld2,trailerwyman,freight,freightcar,freightgrain,metromule,metrotrain2,tankercar,train,traincar2,bus2_dmg,bus2_frag"
local MODEL_NAMES = {}
do
    local mm3 = type(vise) == "table" and vise.mm3_64 or nil
    if type(mm3) == "function" then
        for id in string.gmatch(MODEL_IDS, "[^,]+") do
            local ok, h = pcall(mm3, id)
            if ok and type(h) == "string" then
                local hex = string.match(h, "^0[xX]([0-9a-fA-F]+)$")
                if hex then
                    if #hex < 16 then hex = string.rep("0", 16 - #hex) .. hex end
                    MODEL_NAMES["0x" .. string.upper(hex)] = id
                end
            end
        end
    end
end
V.MODEL_NAMES = MODEL_NAMES

-- 底层工具（全部经过 pcall；不抛异常）

local function natives_available()
    if type(vise) ~= "table" or type(vise.native) ~= "table" then
        return false
    end
    local ok, res = pcall(vise.native.available)
    return ok and res == true
end

local function ncall(name, sig, ...)
    -- 返回 pcall 的全部结果：ok, 返回值...
    return pcall(vise.native.call, name, sig, ...)
end

local function is_handle(h)
    if type(h) ~= "string" or #h ~= 16 then
        return false
    end
    local ok, res = pcall(vise.native.handle_valid, h)
    return ok and res == true
end

local function norm_u64(v)
    if type(v) == "string" then
        local hex = string.match(v, "^0[xX]([0-9a-fA-F]+)$")
        if hex then
            if #hex < 16 then
                hex = string.rep("0", 16 - #hex) .. hex
            end
            return "0x" .. string.upper(hex)
        end
        local dec = tonumber(v)
        if dec then
            return string.format("0x%016X", dec)
        end
        return nil
    elseif type(v) == "number" then
        if v ~= v or v < 0 then
            return nil
        end
        return string.format("0x%016X", v)
    end
    return nil
end

local function hex32(v)
    if type(v) ~= "number" then
        return tostring(v)
    end
    return string.format("0x%08X", v)
end

local function is_num(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function clamp01(v)
    if not is_num(v) then
        return nil
    end
    if v < 0 then
        return 0
    end
    if v > 1 then
        return 1
    end
    return v
end

-- 可审计归属：稳定配置指纹（身份）。只覆盖 model.hash + 已装 mod item 集合（含 4 个油漆槽 item），
-- 不含 condition / lights / dirt / 坐标（会自然变化或随移动改变，不能当身份）。
-- 返回 16 位大写十六进制（两个加盐 JOAAT32）；输入不可读时返回 nil，绝不返回“空指纹”。
function V.fingerprint(snap)
    if type(snap) ~= "table" or type(snap.model) ~= "table" then
        return nil
    end
    local model = norm_u64(snap.model.hash)
    if not model then
        return nil
    end
    local mods = type(snap.mods) == "table" and snap.mods.installed or nil
    if type(mods) ~= "table" then
        return nil
    end
    local seen, list = {}, {}
    for _, id in ipairs(mods) do
        if is_num(id) then
            local n = math.floor(id)
            if not seen[n] then seen[n] = true; list[#list + 1] = n end
        end
    end
    local paint = type(snap.paint) == "table" and snap.paint or {}
    for _, k in ipairs(PAINT_KEYS) do
        local p = paint[k]
        if type(p) == "table" and is_num(p.item) and p.item > 0 then
            local n = math.floor(p.item)
            if not seen[n] then seen[n] = true; list[#list + 1] = n end
        end
    end
    table.sort(list)
    local parts = {}
    for i, n in ipairs(list) do parts[i] = hex32(n) end
    local text = "gallery30.claim.v1|" .. model .. "|" .. #list .. "|" .. table.concat(parts, ",")
    local joaat = type(vise) == "table" and vise.joaat or nil
    if type(joaat) ~= "function" then return nil end
    local oka, a = pcall(joaat, text)
    local okb, b = pcall(joaat, "g30b|" .. text)
    if not (oka and okb) or not is_num(a) or not is_num(b) then return nil end
    return string.format("%08X%08X", a, b)
end

-- 车牌 token：1.0.2.1 只有 VEHICLE::GET_VEHICLE_PLATE_TYPE 可读（没有读/写车牌文字的 native），
-- 所以它只是“弱二级标签”；唯一性来自 handle + snapshot_hash + 坐标，不能单独当归属证明。
local function plate_token_of(snap)
    local p = type(snap) == "table" and snap.plate or nil
    if type(p) ~= "table" then return nil end
    if p.type == nil and p.type_name == nil then return nil end
    return string.format("plt:%s:%s", tostring(p.type ~= nil and p.type or "?"), tostring(p.type_name or "?"))
end
V.plate_token_of = plate_token_of

local function now_iso()
    local t = nil
    if type(vise) == "table" and type(vise.time) == "table" and type(vise.time.now) == "function" then
        local ok, v = pcall(vise.time.now)
        if ok and is_num(v) then t = v end
    end
    if t == nil then return nil, nil end
    local iso = nil
    if type(vise.time.date) == "function" then
        local oki, s = pcall(vise.time.date, "!%Y-%m-%dT%H:%M:%SZ", t)
        if oki and type(s) == "string" then iso = s end
    end
    return iso, t
end

local function add_warning(job, code, detail)
    local msg = code
    if detail ~= nil and tostring(detail) ~= "" then
        msg = code .. ": " .. tostring(detail)
    end
    job.warnings[#job.warnings + 1] = msg
end

local function slot_name(slot)
    return KNOWN_SLOTS[slot] or string.format("SLOT_%08X", slot)
end

local function join_hashes(list)
    local parts = {}
    for i, h in ipairs(list) do
        if i > 12 then
            parts[#parts + 1] = "..."
            break
        end
        parts[#parts + 1] = hex32(h)
    end
    return table.concat(parts, ",")
end

-- 内存读：scrArray** -> u32 数组（只读，vise.memory.read 自带可读性检查）

local function ptr_from_buf(b)
    local lo = buffer.readu32(b, 0)
    local hi = buffer.readu32(b, 4)
    return lo + hi * 4294967296
end

-- 布局依据（VISE 0.9 menu scarlett_runtime.cpp enumerate_vehicle_paint_items）：
--   +0x08 u32 count, +0x0C u32 capacity, +0x10 u32 stride(=4), 内联数据从 +0x28 开始。
-- 兜底再试 count@+0x10 / cap@+0x14 / stride@+0x18（scan_managed_entity_array 的 header[2] 读法）。
local function read_managed_u32_array(ptr)
    ptr = tonumber(ptr) or 0
    if ptr < 0x10000 then
        return nil, "null_pointer"
    end
    local hdr = vise.memory.read(ptr, 0x30)
    if not hdr then
        return nil, "header_unreadable"
    end
    local count = buffer.readu32(hdr, 0x08)
    local cap = buffer.readu32(hdr, 0x0C)
    local stride = buffer.readu32(hdr, 0x10)
    local layout = "count@0x08"
    local sane = (stride == 4) and (cap >= count) and (cap <= 8192) and (count <= 900)
    if not sane then
        local c2 = buffer.readu32(hdr, 0x10)
        local cap2 = buffer.readu32(hdr, 0x14)
        local s2 = buffer.readu32(hdr, 0x18)
        if s2 == 4 and cap2 >= c2 and cap2 <= 8192 and c2 <= 900 then
            count, cap, stride, layout, sane = c2, cap2, s2, "count@0x10", true
        end
    end
    if not sane then
        return nil, string.format("unexpected_array_header(count=%d cap=%d stride=%d)", count, cap, stride)
    end
    if count == 0 then
        return {}, layout
    end
    local mem = vise.memory.read(ptr, 0x28 + count * stride)
    if not mem then
        return nil, "data_unreadable"
    end
    local out = table.create(count)
    for i = 0, count - 1 do
        out[i + 1] = buffer.readu32(mem, 0x28 + i * stride)
    end
    return out, layout
end

local function read_vehicle_mod_hashes(veh)
    local out = buffer.create(16)
    local ok, err = ncall("VEHICLE::_GET_MOD_ITEMS_ON_VEHICLE", "h,buf->", veh, out)
    if not ok then
        return nil, "native:" .. tostring(err)
    end
    local ptr = ptr_from_buf(out)
    if ptr == 0 then
        return {}, "null_array"
    end
    local arr, layout = read_managed_u32_array(ptr)
    if not arr then
        return nil, layout
    end
    local seen, list = {}, {}
    for _, h in ipairs(arr) do
        if h ~= 0 and not seen[h] then
            seen[h] = true
            list[#list + 1] = h
        end
    end
    return list, layout
end

local function read_vehicle_slot_hashes(veh)
    local out = buffer.create(16)
    local ok, err = ncall("VEHICLE::_GET_MOD_SLOTS_FOR_VEHICLE", "h,buf->", veh, out)
    if not ok then
        return nil, "native:" .. tostring(err)
    end
    local ptr = ptr_from_buf(out)
    if ptr == 0 then
        return {}, "null_array"
    end
    local arr, layout = read_managed_u32_array(ptr)
    if not arr then
        return nil, layout
    end
    local seen, list = {}, {}
    for _, h in ipairs(arr) do
        if h ~= 0 and not seen[h] then
            seen[h] = true
            list[#list + 1] = h
        end
    end
    return list, layout
end

-- 读取辅助：油漆 / 灯光 / 车况 / 车型显示名

local function paint_rgb(item)
    local rb = buffer.create(16)
    local gb = buffer.create(16)
    local bb = buffer.create(16)
    local ok, res = ncall("VEHICLE::_GET_PURCHASABLE_PAINT_RGB", "u32,buf,buf,buf->b", item, rb, gb, bb)
    if not ok or res ~= true then
        return nil
    end
    local r = math.floor(buffer.readi32(rb, 0) + 0.5)
    local g = math.floor(buffer.readi32(gb, 0) + 0.5)
    local b = math.floor(buffer.readi32(bb, 0) + 0.5)
    if r < 0 or r > 255 or g < 0 or g > 255 or b < 0 or b > 255 then
        return nil
    end
    return { r = r, g = g, b = b }
end

local function read_paint_state(veh)
    local paint = {}
    for _, key in ipairs(PAINT_KEYS) do
        local slot = PAINT_SLOTS[key]
        local ok, item = ncall("VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE", "h,u32->u32", veh, slot)
        if ok and is_num(item) and item > 0 and item ~= 0xFFFFFFFF then
            local entry = { slot = slot, slot_name = KNOWN_SLOTS[slot], item = item }
            local rgb = paint_rgb(item)
            if rgb then
                entry.r, entry.g, entry.b = rgb.r, rgb.g, rgb.b
                entry.rgb = { rgb.r, rgb.g, rgb.b }
                entry.hex = string.format("#%02X%02X%02X", rgb.r, rgb.g, rgb.b)
            end
            paint[key] = entry
        end
    end
    return paint
end

local function lookup_model_label(hash)
    local ok, label = ncall("VEHICLE::GET_DISPLAY_NAME_FROM_VEHICLE_MODEL", "u64->u32", hash)
    if not ok or type(label) ~= "number" or label == 0 then
        return nil
    end
    local out = buffer.create(256)
    local ok2, n = ncall("VISE::_GET_TEXT_LABEL", "u32,buf,i32->i32", label, out, 256)
    if not ok2 or type(n) ~= "number" or n <= 0 then
        return nil
    end
    local s = buffer.readstring(out, 0, n)
    if type(s) ~= "string" or #s == 0 then
        return nil
    end
    -- 去掉可能的 NUL 结尾
    local z = string.find(s, "\0", 1, true)
    if z then
        s = string.sub(s, 1, z - 1)
    end
    if #s == 0 then
        return nil
    end
    return s
end

local function read_lights(veh)
    local groups = {}
    for _, g in ipairs(LIGHT_GROUPS) do
        local oks, on = ncall("VEHICLE::_GET_LIGHTS_STATE", "h,u32->b", veh, g.hash)
        local okf, flag = ncall("VEHICLE::_GET_LIGHTS_FLAG", "h,u32->b", veh, g.hash)
        groups[#groups + 1] = {
            hash = g.hash,
            name = g.name,
            on = (oks and on == true),
            flag = (okf and flag == true),
            volatile = g.volatile == true,
        }
    end
    return groups
end

local function read_condition(veh)
    local c = {}
    local ok, v
    ok, v = ncall("VEHICLE::GET_VEHICLE_DIRT_LEVEL", "h->f32", veh)
    if ok and is_num(v) then c.dirt = v end
    ok, v = ncall("VEHICLE::_GET_INTERIOR_DIRT_LEVEL", "h->f32", veh)
    if ok and is_num(v) then c.interior_dirt = v end
    ok, v = ncall("VEHICLE::_GET_MUD_LEVEL", "h->f32", veh)
    if ok and is_num(v) then c.mud = v end
    ok, v = ncall("VEHICLE::GET_VEHICLE_ENGINE_HEALTH", "h->f32", veh)
    if ok and is_num(v) then c.engine_health = v end
    ok, v = ncall("VEHICLE::GET_VEHICLE_BODY_HEALTH", "h->f32", veh)
    if ok and is_num(v) then c.body_health = v end
    ok, v = ncall("VEHICLE::GET_VEHICLE_PETROL_TANK_HEALTH", "h->f32", veh)
    if ok and is_num(v) then c.petrol_tank_health = v end
    ok, v = ncall("VEHICLE::GET_VEHICLE_TYRES_CAN_BURST", "h->b", veh)
    if ok and type(v) == "boolean" then c.tyres_can_burst = v end
    ok, v = ncall("VEHICLE::GET_IS_VEHICLE_ENGINE_RUNNING", "h->b", veh)
    if ok and type(v) == "boolean" then c.engine_running = v end
    ok, v = ncall("VEHICLE::_GET_VEHICLE_WHEEL_COUNT", "h->i32", veh)
    if ok and type(v) == "number" then c.wheel_count = v end
    ok, v = ncall("VEHICLE::DOES_VEHICLE_HAVE_ROOF", "h->b", veh)
    if ok and type(v) == "boolean" then c.has_roof = v end
    ok, v = ncall("VEHICLE::GET_CONVERTIBLE_ROOF_STATE", "h->i32", veh)
    if ok and type(v) == "number" then
        c.roof_state = v
        c.roof_state_name = ROOF_STATE_NAMES[v]
    end
    local burst = {}
    local limit = 4
    if type(c.wheel_count) == "number" and c.wheel_count > 4 then
        limit = math.min(8, c.wheel_count)
    end
    for i = 0, limit - 1 do
        local okt, b = ncall("VEHICLE::IS_VEHICLE_TYRE_BURST", "h,i32,b->b", veh, i, true)
        if okt and b == true then
            burst[#burst + 1] = i
        end
    end
    c.tyres_burst = burst
    return c
end

local function resolve_model_hash(snap)
    if type(snap) ~= "table" then
        return nil
    end
    local m = snap.model
    if type(m) == "table" then
        if type(m.hash) == "string" or type(m.hash) == "number" then
            local h = norm_u64(m.hash)
            if h then return h end
        end
        if type(m.name) == "string" and m.name ~= "" then
            local ok, h = pcall(vise.mm3_64, m.name)
            if ok then return norm_u64(h) end
        end
    end
    if type(snap.model_hash) == "string" or type(snap.model_hash) == "number" then
        local h = norm_u64(snap.model_hash)
        if h then return h end
    end
    if type(snap.model_name) == "string" and snap.model_name ~= "" then
        local ok, h = pcall(vise.mm3_64, snap.model_name)
        if ok then return norm_u64(h) end
    end
    return nil
end

-- capture：读一辆游戏内车辆 -> 纯 table 快照

local function capture_impl(handle, opts)
    opts = opts or {}
    local unavailable = {}
    local warnings = {}
    local function unavail(field, reason)
        unavailable[#unavailable + 1] = field .. ": " .. reason
    end
    for _, line in ipairs(V.LIMITATIONS) do
        unavailable[#unavailable + 1] = line
    end
    local snap = {
        schema = V.SCHEMA,
        build = V.BUILD,
        module_version = V.VERSION,
        model = {},
        paint = {},
        mods = {},
        plate = {},
        glazing = {},
        lights = { groups = {} },
        condition = {},
        extras = {},
        unavailable = unavailable,
        warnings = warnings,
    }

    -- 车型
    local okm, model_raw = ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", handle)
    if not okm or model_raw == nil then
        return nil, "ENTITY::GET_ENTITY_MODEL 失败: " .. tostring(model_raw)
    end
    local hash = norm_u64(model_raw)
    if not hash then
        return nil, "ENTITY::GET_ENTITY_MODEL 返回了无法解析的哈希: " .. tostring(model_raw)
    end
    local id = MODEL_NAMES[hash]
    local disp = nil
    local label_text = lookup_model_label(hash)
    snap.model = {
        hash = hash,
        name = id,
        display = disp or label_text,
        label = label_text,
        hash_source = "ENTITY::GET_ENTITY_MODEL",
    }
    if not id then
        warnings[#warnings + 1] = "model.name: " .. hash .. " 不在内置 329 车型名表（可能是 add-on / 变体），只有 hash"
    end
    if not snap.model.display then
        unavail("model.display", "GET_DISPLAY_NAME_FROM_VEHICLE_MODEL + VISE::_GET_TEXT_LABEL 未返回文本")
    end
    local okc, cls = ncall("VEHICLE::GET_VEHICLE_CLASS", "h->i32", handle)
    if okc and is_num(cls) then
        snap.model.class_id = cls
        snap.model.class_name = V.VEHICLE_CLASS_NAMES[cls]
    end
    local oks, seats = ncall("VEHICLE::GET_VEHICLE_MODEL_NUMBER_OF_SEATS", "u64->i32", hash)
    if oks and is_num(seats) and seats >= 0 then
        snap.model.seats = seats
    end

    -- 油漆（4 个槽：item hash + RGB）
    local paint = read_paint_state(handle)
    snap.paint = paint
    if next(paint) == nil then
        warnings[#warnings + 1] = "paint: 4 个油漆槽都没读到 item（车可能尚未装配/读取失败）"
    end

    -- 所有已装 mod items（轮毂/轮毂色/窗膜/涂装/尾翼保险杠/霓虹/氙灯/胎烟/车牌样式/附件…都在这里）
    local mods = {
        ok = false,
        source = "VEHICLE::_GET_MOD_ITEMS_ON_VEHICLE",
        source_sig = "h,buf->",
        installed = {},
        items = {},
        slots_available = {},
    }
    local list, how = read_vehicle_mod_hashes(handle)
    if list then
        mods.ok = true
        mods.array_layout = how
        local seen = {}
        for _, h in ipairs(list) do
            if not seen[h] then
                seen[h] = true
                mods.installed[#mods.installed + 1] = h
            end
        end
    else
        mods.read_error = tostring(how)
        warnings[#warnings + 1] = "mods: 读取已装 mod items 失败 (" .. tostring(how) .. ")，只能靠 4 个油漆槽恢复"
    end
    -- 把油漆槽里的 item 合并进 installed（_GET_MOD_ITEMS_ON_VEHICLE 若漏掉油漆也能恢复）
    local seen_all = {}
    for _, h in ipairs(mods.installed) do
        seen_all[h] = true
    end
    for _, key in ipairs(PAINT_KEYS) do
        local p = paint[key]
        if p and type(p.item) == "number" and not seen_all[p.item] then
            seen_all[p.item] = true
            mods.installed[#mods.installed + 1] = p.item
        end
    end
    for _, h in ipairs(mods.installed) do
        local oksl, slot = ncall("VEHICLE::_GET_VEHICLE_MOD_ITEM_SLOT", "u32->u32", h)
        local item = { item = h, slot = nil, slot_name = nil }
        if oksl and is_num(slot) and slot > 0 and slot ~= 0xFFFFFFFF then
            item.slot = slot
            item.slot_name = slot_name(slot)
        else
            warnings[#warnings + 1] = "mods.item_slot: " .. hex32(h) .. " 取不到槽位（保留 item hash，仍可尝试恢复）"
        end
        mods.items[#mods.items + 1] = item
    end
    local slots, how2 = read_vehicle_slot_hashes(handle)
    if slots then
        mods.slots_available = slots
        mods.slots_layout = how2
        local names = {}
        for _, s in ipairs(slots) do
            names[#names + 1] = { slot = s, name = slot_name(s) }
        end
        mods.slots_available_named = names
    else
        warnings[#warnings + 1] = "mods.slots_available: _GET_MOD_SLOTS_FOR_VEHICLE 读取失败 (" .. tostring(how2) .. ")"
    end
    snap.mods = mods

    -- 车牌：只有类型可读；文字读不到；样式在 mods 里
    local okp, ptype = ncall("VEHICLE::GET_VEHICLE_PLATE_TYPE", "h->i32", handle)
    snap.plate = {
        type = (okp and is_num(ptype)) and ptype or nil,
        type_name = (okp and is_num(ptype)) and V.PLATE_TYPE_NAMES[ptype] or nil,
        text = nil,
        text_readable = false,
        text_restorable = false,
        style_item = nil,
        style_slot = nil,
        style_in_mods = true,
    }
    if not okp then
        unavail("plate.type", "GET_VEHICLE_PLATE_TYPE 调用失败: " .. tostring(ptype))
    end

    -- 车窗：只能读“是否有贴膜”(1/-1)；等级/颜色是 mod item
    local okt, wt = ncall("VEHICLE::_GET_VEHICLE_WINDOW_TINT", "h->i32", handle)
    snap.glazing = {
        window_tint_raw = (okt and is_num(wt)) and wt or nil,
        tinted = (okt and wt == 1),
        tint_is_mod_item = true,
    }
    if not okt then
        warnings[#warnings + 1] = "glazing.window_tint: _GET_VEHICLE_WINDOW_TINT 调用失败: " .. tostring(wt)
    end

    -- 灯光组（21 个注册 hash；记录 on/flag）
    local ok_l, groups = pcall(read_lights, handle)
    if ok_l then
        snap.lights = {
            source = "VEHICLE::_GET_LIGHTS_STATE + _GET_LIGHTS_FLAG (21 registered group hashes)",
            groups = groups,
        }
    else
        warnings[#warnings + 1] = "lights: 读取灯光组失败: " .. tostring(groups)
    end

    -- 车况
    local ok_c, cond = pcall(read_condition, handle)
    if ok_c then
        snap.condition = cond
    else
        warnings[#warnings + 1] = "condition: 读取车况失败: " .. tostring(cond)
    end

    -- 外观附件（归到 extras 视图；实际是 mod items）
    local EXTRA_SLOTS = {
        [SLOT.PROPSET_EXTERIOR] = true, [SLOT.PROPSET_INTERIOR] = true, [SLOT.UTILITY] = true,
        [SLOT.CARGO] = true, [SLOT.ROOF] = true, [SLOT.CONVERTIBLE_ROOF] = true,
        [SLOT.INTERIOR] = true, [SLOT.INTERIOR_PROPSET] = true, [SLOT.INTERIOR_ACCESSORIES] = true,
    }
    local extra_items = {}
    for _, it in ipairs(mods.items) do
        if it.slot and EXTRA_SLOTS[it.slot] then
            extra_items[#extra_items + 1] = it.item
        end
    end
    snap.extras = {
        readable = false,
        restorable = false,
        reason = "1.0.2.1 无 SET_VEHICLE_EXTRA；外观附件以 mod items 表达，已随 mods 捕获/恢复",
        mod_items = extra_items,
        mod_slots = {
            PROPSET_EXTERIOR = SLOT.PROPSET_EXTERIOR,
            PROPSET_INTERIOR = SLOT.PROPSET_INTERIOR,
            UTILITY = SLOT.UTILITY,
            CARGO = SLOT.CARGO,
            ROOF = SLOT.ROOF,
            CONVERTIBLE_ROOF = SLOT.CONVERTIBLE_ROOF,
            INTERIOR = SLOT.INTERIOR,
            INTERIOR_PROPSET = SLOT.INTERIOR_PROPSET,
            INTERIOR_ACCESSORIES = SLOT.INTERIOR_ACCESSORIES,
        },
    }

    snap.capture = {
        source = "garage_vehicle.capture",
        module_version = V.VERSION,
        build = V.BUILD,
        options = { include_slots = true },
    }
    return snap
end

-- 作业框架（spawn / apply 都是 tick 驱动的 job）

local JOBS = {}
local REGISTRY = {} -- [handle] = { job = id, kind = "spawn"|"apply", model = "0x..." }
local SEQ = 0
local MAX_FINISHED = 40

local release_model_ref
local notify_done
local finish_job
local plan_restore
local spawn_begin
local step_job_body

local function normalise_opts(kind, opts)
    local o = {}
    for k, v in pairs(DEFAULT_OPTS) do
        o[k] = v
    end
    if type(opts) == "table" then
        for k, v in pairs(opts) do
            if v ~= nil then
                o[k] = v
            end
        end
    end
    if o.mode ~= "full" and o.mode ~= "appearance" and o.mode ~= "paint" then
        o.mode = "full"
    end
    for _, key in ipairs({ "timeout", "model_timeout", "locate_timeout", "apply_timeout", "locate_radius" }) do
        if not is_num(o[key]) or o[key] <= 0 then
            o[key] = DEFAULT_OPTS[key]
        end
    end
    if not is_num(o.settle_ticks) or o.settle_ticks < 0 then
        o.settle_ticks = DEFAULT_OPTS.settle_ticks
    end
    o.settle_ticks = math.floor(o.settle_ticks)
    if kind == "apply" then
        o.freeze = false -- apply 不改冻结状态
        o.place_on_ground = false
    end
    return o
end

local function make_failed_job(kind, code, message)
    SEQ = SEQ + 1
    return {
        id = SEQ, kind = kind, status = "failed", done = true, ok = false, partial = false,
        error_code = code, error = message, warnings = {}, restored = {}, _t = 0, _phase = "done",
        _notified = true, _snapshot_ref = nil,
    }
end

local function trim_jobs()
    local finished = 0
    for _, j in ipairs(JOBS) do
        if j.done then finished = finished + 1 end
    end
    if finished <= MAX_FINISHED then
        return
    end
    local drop = {}
    for _, j in ipairs(JOBS) do
        if finished <= MAX_FINISHED then break end
        if j.done then
            drop[j] = true
            finished = finished - 1
        end
    end
    local kept = {}
    for _, j in ipairs(JOBS) do
        if not drop[j] then kept[#kept + 1] = j end
    end
    JOBS = kept
end

local function new_job(kind, snapshot, opts)
    SEQ = SEQ + 1
    return {
        id = SEQ, kind = kind, status = "queued", done = false, ok = false, partial = false,
        handle = nil, error = nil, error_code = nil,
        warnings = {}, restored = {},
        snapshot = snapshot, opts = opts,
        _t = 0, _phase = "queued", _notified = false, _model = nil, _requested = false, _model_released = false,
    }
end

release_model_ref = function(job)
    if job._requested and not job._model_released and not job.opts.keep_model_loaded then
        job._model_released = true
        ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", job._model)
    end
end

notify_done = function(job)
    if job._notified then
        return
    end
    job._notified = true
    local cb = job.opts and job.opts.on_done
    if type(cb) == "function" then
        local ok, err = pcall(cb, job)
        if not ok then
            job.warnings[#job.warnings + 1] = "on_done_error: " .. tostring(err)
        end
    end
end

-- ===== 回收边界（2026-12-22 实测 + 反汇编，证据见 work/deepseek-v20/reclaim/reclaim-plan.md）=====
-- VISE::_CREATE_VEHICLE 直接向车辆创建队列提交请求（script_hash=0、无 script task），造出的车
-- 没有本脚本的 script-handler owner：GET_ENTITY_SCRIPT=0、DOES_ENTITY_BELONG_TO_THIS_SCRIPT=false、
-- _DOES_THREAD_OWN_THIS_ENTITY=false。实测（probe 23:44:48–23:45:10）与反汇编显示：所有删除/释放
-- native 都汇聚到同一道门：
--   * VEHICLE::DELETE_VEHICLE / ENTITY::DELETE_ENTITY（buf-> 指针）→ 终局 0x01D291E0：
--       owner([component]+0x38) == GetCurrentScriptHandler() 才继续；否则静默跳过，但仍把调用方
--       16B handle buffer 清零（所以 buf_zeroed=true 不能当“已删除”证据）。
--   * ENTITY::_DELETE_ENTITY_DEFERRED（h-> by value）→ 先过 0x02F5AB40 的 BG-script 权限门（Luau tick
--       在借用的 rich gameplay script 线程里跑，过不了）→ 车辆分支仍 jmp 0x01D291E0 同一道 owner 门。
--   * VEHICLE::_FLAG_VEHICLE_FOR_DELETION（buf->，ABI 已由反汇编确认）→ 同一 0x01D291E0，同样的 owner 门，flag=1。
--   * SET_ENTITY_AS_NO_LONGER_NEEDED / SET_VEHICLE_AS_NO_LONGER_NEEDED（buf->）→ 0x01556B00 先比较
--       owner == GetCurrentScriptHandler()；不匹配直接返回、连 handle 都不清零（A4/A5/A7 buf_zeroed=false）。
--   * SET_ENTITY_AS_MISSION_ENTITY(h,true,true) 只在“当前 handler 已是 owner”时早退，否则只置 mission 标志，
--       不写 owner；SET_ENTITY_AS_MISSION_ENTITY(h,false,false) 也清不掉 mission（实测 mission 仍 true）。
-- 结论：本版（1.0.2.1 + VISE 0.9.5 Luau）无法真正回收 VISE::_CREATE_VEHICLE 造出的车。
-- 所以本模块**不再调用任何 delete / no-longer-needed native**（它们只会 no-op 或清零调用方 handle，
-- 不能证明实体消失）。release 仅做“身份验证通过的停用登记”，返回 degraded_not_deleted；实体保持登记，
-- 由调用方隐藏/冻结并在记录与日志里显式写 DEGRADED。绝不按返回值清空登记。
V.RECLAIM_SUPPORTED = false
V.RECLAIM_REASON = "owner-gate: 0x01D291E0 requires entity script-owner == GetCurrentScriptHandler(); a VISE::_CREATE_VEHICLE car has no matching owner (GET_ENTITY_SCRIPT=0, belong=false, thread_own=false)"

-- verify_tracked_entity：只读身份复核；release 与调用方定期验证共用。任何一项不满足都不算“确认归属”。
function V.verify_tracked(handle, rec)
    if not is_handle(handle) then return false, "invalid_handle" end
    if type(rec) ~= "table" then return false, "no_record" end
    local okx, ex = ncall("ENTITY::DOES_ENTITY_EXIST", "h->b", handle)
    if not (okx and ex == true) then return false, "not_exist" end
    local okv, isv = ncall("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", handle)
    if okv and isv ~= true then return false, "not_a_vehicle" end
    local okm, mh = ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", handle)
    if not (okm and norm_u64(mh) == norm_u64(rec.model or "")) then return false, "model_mismatch" end
    if is_num(rec.x) and is_num(rec.y) and is_num(rec.z) then
        local okp, px, py, pz = ncall("ENTITY::GET_ENTITY_COORDS", "h,b->v3", handle, true)
        if not (okp and is_num(px)) then return false, "coords_unreadable" end
        local dx, dy, dz = px - rec.x, py - rec.y, pz - rec.z
        if math.sqrt(dx * dx + dy * dy + dz * dz) > 0.75 then return false, "position_mismatch" end
    end
    if type(rec.snapshot_hash) == "string" then
        local list, how = read_vehicle_mod_hashes(handle)
        if not list then return false, "mods_unreadable:" .. tostring(how) end
        local fp = V.fingerprint({ model = { hash = rec.model }, mods = { installed = list }, paint = read_paint_state(handle) })
        if fp ~= rec.snapshot_hash then return false, "fingerprint_mismatch" end
    end
    if type(rec.plate_token) == "string" then
        -- plate_token 只作弱标签（形如 plt:0:front_and_back）；只比对可解析的 type 部分。
        local okp, ptype = ncall("VEHICLE::GET_VEHICLE_PLATE_TYPE", "h->i32", handle)
        local want_type = tonumber(string.match(rec.plate_token, "^plt:([^:]+):"))
        if okp and is_num(ptype) and want_type ~= nil and want_type ~= ptype then
            return false, "plate_type_mismatch"
        end
    end
    return true, "ok"
end

finish_job = function(job, ok, code, detail)
    if job.done then
        return
    end
    release_model_ref(job)
    if ok then
        job.ok = true
        job.status = "ready"
    else
        job.ok = false
        job.error_code = code or "failed"
        job.error = detail or code or "failed"
        -- 不再“失败即删除”。已认领实体保留在 REGISTRY 与审计记录里（orphaned/degraded），
        -- 由调用方隐藏/冻结并显式标记；绝不把未确认消失的 handle 从登记里抹掉。
        if job.kind == "spawn" and job.handle then
            local rec = REGISTRY[job.handle]
            if rec then
                local iso, unix = now_iso()
                rec.orphaned = true
                rec.orphan_reason = tostring(code or "failed")
                rec.orphaned_at = iso
                rec.orphaned_unix = unix
                job._kept_handle = job.handle
            end
        end
        job.status = "failed"
    end
    job.done = true
    job._phase = "done"
    notify_done(job)
    trim_jobs()
end

-- 恢复（apply / spawn 共用）：mods -> paint -> lights/condition

local function apply_post(job)
    local handle, snap, o = job.handle, job.snapshot, job.opts
    local restored = job.restored
    if o.mode ~= "full" then
        return
    end
    -- 灯光组：只恢复 on==true 且非 volatile 的组
    if o.lights ~= false and type(snap.lights) == "table" and type(snap.lights.groups) == "table" then
        local n = 0
        for _, g in ipairs(snap.lights.groups) do
            if g.on == true and g.volatile ~= true and is_num(g.hash) then
                local ok, err = ncall("VEHICLE::_SET_LIGHTS_STATE", "h,u32,b,i32,i32->", handle, g.hash, true, 0, 0)
                if ok then
                    n = n + 1
                else
                    add_warning(job, "lights_set_failed", hex32(g.hash) .. ": " .. tostring(err))
                    job.partial = true
                end
            end
        end
        restored.lights_on = n
    end
    -- 车况（注意：不调用 SET_VEHICLE_FIXED —— 1.0.2.1 它会重置预设 mod）
    if o.condition ~= false and type(snap.condition) == "table" then
        local c = snap.condition
        local function setf(name, key, lo, hi)
            local v = clamp01(c[key])
            if v == nil then return end
            if lo ~= nil and v < lo then v = lo end
            if hi ~= nil and v > hi then v = hi end
            local ok, err = ncall(name, "h,f32->", handle, v)
            if ok then
                restored[key] = v
            else
                add_warning(job, "condition_set_failed", key .. ": " .. tostring(err))
                job.partial = true
            end
        end
        setf("VEHICLE::SET_VEHICLE_DIRT_LEVEL", "dirt")
        setf("VEHICLE::_SET_INTERIOR_DIRT_LEVEL", "interior_dirt")
        setf("VEHICLE::_SET_MUD_LEVEL_FOR_VEHICLE", "mud")
        setf("VEHICLE::SET_VEHICLE_ENGINE_HEALTH", "engine_health")
        setf("VEHICLE::SET_VEHICLE_BODY_HEALTH", "body_health")
        setf("VEHICLE::SET_VEHICLE_PETROL_TANK_HEALTH", "petrol_tank_health")
        if type(c.tyres_can_burst) == "boolean" then
            local ok, err = ncall("VEHICLE::SET_VEHICLE_TYRES_CAN_BURST", "h,b->", handle, c.tyres_can_burst)
            if ok then
                restored.tyres_can_burst = c.tyres_can_burst
            else
                add_warning(job, "condition_set_failed", "tyres_can_burst: " .. tostring(err))
                job.partial = true
            end
        end
        if o.tyres ~= false and type(c.tyres_burst) == "table" and #c.tyres_burst > 0 then
            local n = 0
            for _, idx in ipairs(c.tyres_burst) do
                if is_num(idx) and idx >= 0 and idx <= 7 and idx == math.floor(idx) then
                    local okt, isb = ncall("VEHICLE::IS_VEHICLE_TYRE_BURST", "h,i32,b->b", handle, idx, true)
                    if not (okt and isb == true) then
                        local okb, err = ncall("VEHICLE::SET_VEHICLE_TYRE_BURST", "h,i32,b,f32->", handle, idx, true, 1000.0)
                        if okb then
                            n = n + 1
                        else
                            add_warning(job, "tyre_burst_set_failed", tostring(idx) .. ": " .. tostring(err))
                            job.partial = true
                        end
                    end
                end
            end
            restored.tyres_burst_set = n
        end
    end
end

local function step_restore(job, dt)
    local handle, plan, o, snap = job.handle, job._plan, job.opts, job.snapshot
    local t = job._t
    if plan == nil then
        finish_job(job, false, "internal_error", "restore plan missing")
        return
    end
    local stage = plan.stage
    if stage == "removal_send" then
        if plan.removal_i > #plan.removals then
            plan.stage = "removal_wait"
            plan.removal_deadline = t + 3.0
            plan.next_check = 0
            return
        end
        local last = math.min(plan.removal_i + plan.batch - 1, #plan.removals)
        for i = plan.removal_i, last do
            local ok, err = ncall("VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", handle, plan.removals[i])
            if not ok then
                add_warning(job, "mod_remove_call_failed", hex32(plan.removals[i]) .. ": " .. tostring(err))
                job.partial = true
            end
        end
        plan.removal_i = last + 1
        plan.removal_deadline = t + 3.0
        return
    elseif stage == "removal_wait" then
        if t < plan.next_check then
            return
        end
        plan.next_check = t + 0.1
        local present = {}
        for _,id in ipairs(read_vehicle_mod_hashes(handle) or {}) do present[id]=true end
        local pending = false
        for _, h in ipairs(plan.removals) do
            local ok, inst = true, present[h]
            if (not ok) or inst == true then
                pending = true
                break
            end
        end
        if not pending then
            job.restored.mods_removed = #plan.removals
            plan.stage = "add_send"
            return
        end
        if t >= plan.removal_deadline then
            add_warning(job, "mod_remove_timeout", "部分旧 mod item 在 3 秒内没有消失，继续装快照里的 items")
            job.partial = true
            job.restored.mods_removed = #plan.removals
            plan.stage = "add_send"
        end
        return
    elseif stage == "add_send" then
        local present = {}
        for _,id in ipairs(read_vehicle_mod_hashes(handle) or {}) do present[id]=true end
        local sent = 0
        while plan.add_i <= #plan.want and sent < plan.batch do
            local h = plan.want[plan.add_i]
            plan.add_i = plan.add_i + 1
            local oki, inst = true, present[h]
            if not (oki and inst == true) then
                local oks, slot = ncall("VEHICLE::_GET_VEHICLE_MOD_ITEM_SLOT", "u32->u32", h)
                if (not oks) or not is_num(slot) or slot <= 0 or slot == 0xFFFFFFFF then
                    add_warning(job, "mod_item_unknown", hex32(h) .. " 不在本车/本版本可装列表")
                    job.partial = true
                else
                    local oka, err = ncall("VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE", "h,u32,b->", handle, h, true)
                    if not oka then
                        add_warning(job, "mod_add_call_failed", hex32(h) .. ": " .. tostring(err))
                        job.partial = true
                    end
                    sent = sent + 1
                end
            end
        end
        if plan.add_i > #plan.want then
            plan.stage = "add_wait"
            plan.verify_deadline = t + (o.apply_timeout or 4.0)
            plan.next_check = t + 0.2
            plan.verified = false
        end
        return
    elseif stage == "add_wait" then
        if t < plan.next_check then
            return
        end
        plan.next_check = t + 0.15
        local cur = read_vehicle_mod_hashes(handle)
        if cur then
            plan.verified = true
            local cur_set = {}
            for _, h in ipairs(cur) do cur_set[h] = true end
            local missing, extras = {}, {}
            for _, h in ipairs(plan.want) do
                if not cur_set[h] then missing[#missing + 1] = h end
            end
            if not plan.merge then
                for _, h in ipairs(cur) do
                    if not plan.want_set[h] then extras[#extras + 1] = h end
                end
            end
            plan.missing = missing
            if #missing > 0 and t > plan.verify_deadline-2.4 and not plan.retried then
                plan.retried=true;plan.add_i=1;plan.stage="add_send";return
            end
            plan.extras = extras
            if #missing == 0 and #extras == 0 then
                job.restored.mods_verified = true
                plan.stage = "paint_check"
                return
            end
        end
        if t >= plan.verify_deadline then
            local missing = plan.missing or {}
            local extras = plan.extras or {}
            if not plan.verified then
                add_warning(job, "mods_verify_unreadable", "_GET_MOD_ITEMS_ON_VEHICLE 在验证阶段读不到，无法确认 mod 是否装全")
                job.partial = true
            else
                if #missing > 0 then
                    add_warning(job, "mods_missing_after_restore", join_hashes(missing))
                    job.partial = true
                end
                if #extras > 0 then
                    add_warning(job, "mods_extra_after_restore", join_hashes(extras))
                    job.partial = true
                end
            end
            plan.stage = "paint_check"
        end
        return
    elseif stage == "paint_check" then
        local mism = {}
        for _, key in ipairs(PAINT_KEYS) do
            local p = type(snap.paint) == "table" and snap.paint[key] or nil
            if type(p) == "table" and is_num(p.item) and p.item > 0 and p.item ~= 0xFFFFFFFF then
                local ok, cur = ncall("VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE", "h,u32->u32", handle, PAINT_SLOTS[key])
                if not ok or cur ~= p.item then
                    mism[#mism + 1] = { key = key, want = p.item }
                end
            end
        end
        if #mism == 0 then
            plan.stage = "post"
            return
        end
        if (plan.paint_deadline or 0) == 0 then
            for _, m in ipairs(mism) do
                ncall("VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE", "h,u32,b->", handle, m.want, true)
            end
            plan.paint_deadline = t + 1.2
            plan.paint_tries = (plan.paint_tries or 0) + 1
            return
        end
        if t < plan.paint_deadline then
            return
        end
        if (plan.paint_tries or 0) < 2 then
            plan.paint_deadline = 0
            return
        end
        for _, m in ipairs(mism) do
            add_warning(job, "paint_slot_mismatch", m.key .. " want " .. hex32(m.want))
        end
        job.partial = true
        plan.stage = "post"
        return
    elseif stage == "post" then
        plan.stage = "done"
        local okp, err = pcall(apply_post, job)
        if not okp then
            add_warning(job, "post_apply_error", tostring(err))
            job.partial = true
        end
        finish_job(job, true)
        return
    end
end

plan_restore = function(job)
    local snap, o, handle = job.snapshot, job.opts, job.handle
    local want, seen = {}, {}
    local function add(h)
        if is_num(h) and h > 0 and h ~= 0xFFFFFFFF and not seen[h] then
            seen[h] = true
            want[#want + 1] = h
        end
    end
    local mods_complete = false
    if type(snap.mods) == "table" and snap.mods.ok == true then
        if type(snap.mods.installed) == "table" then
            for _, h in ipairs(snap.mods.installed) do add(h) end
            mods_complete = true
        elseif type(snap.mods.items) == "table" then
            for _, it in ipairs(snap.mods.items) do
                if type(it) == "table" then add(it.item or it.hash) else add(it) end
            end
            mods_complete = true
        end
    end
    local paint_want = {}
    if type(snap.paint) == "table" then
        for _, key in ipairs(PAINT_KEYS) do
            local p = snap.paint[key]
            if type(p) == "table" and is_num(p.item) and p.item > 0 and p.item ~= 0xFFFFFFFF then
                paint_want[#paint_want + 1] = p.item
            end
        end
    end
    if o.mode == "paint" or not mods_complete then
        want, seen = {}, {}
        for _, h in ipairs(paint_want) do add(h) end
    else
        for _, h in ipairs(paint_want) do add(h) end
    end
    local merge = (o.merge == true) or (o.mode == "paint") or (not mods_complete)
    if not mods_complete and o.mode ~= "paint" then
        add_warning(job, "mods_unavailable", "快照没有完整 mods 列表；只恢复油漆槽，其余 mod 保留目标车现有值")
        job.partial = true
    end
    local plan = {
        want = want, want_set = seen, merge = merge, removals = {}, removal_i = 1, add_i = 1,
        stage = "removal_send", batch = 1, removal_deadline = 0, verify_deadline = 0,
        paint_deadline = 0, next_check = 0, mods_complete = mods_complete,
        missing = {}, extras = {}, verified = false,
    }
    if o.mode ~= "paint" then
        local cur, why = read_vehicle_mod_hashes(handle)
        if cur then
            plan.cur_ok = true
            if not merge then
                for _, h in ipairs(cur) do
                    if not seen[h] then plan.removals[#plan.removals + 1] = h end
                end
            end
        else
            plan.cur_ok = false
            add_warning(job, "mods_remove_read_failed", "读取当前已装 mod 失败: " .. tostring(why))
            job.partial = true
        end
    end
    job._plan = plan
    job._phase = "restore"
    job._phase_t = 0
    job.status = "restoring"
end

-- spawn 状态机

local function has_handle_in_registry(h)
    return REGISTRY[h] ~= nil
end

-- 队首：JOBS 里最早的、尚未认领 handle 的 spawn 作业（model/locate 阶段）；只有它能提交 _CREATE_VEHICLE。
-- 其余在 model 阶段的作业只预加载模型（最多 3 个同时），等队首认领后依次接棒。
local function spawn_is_head(job)
    for _, j in ipairs(JOBS) do
        if j == job then
            return true
        end
        if j.kind == "spawn" and not j.done and (j._phase == "model" or j._phase == "locate") then
            return false
        end
    end
    return false
end

spawn_begin = function(job)
    local o = job.opts
    local model = job._model
    local okv, valid = ncall("STREAMING::IS_MODEL_VALID", "u64->b", model)
    local okw, isveh = ncall("STREAMING::IS_MODEL_A_VEHICLE", "u64->b", model)
    if not (okv and valid == true and okw and isveh == true) then
        finish_job(job, false, "invalid_model", "STREAMING 不认这个车辆模型: " .. tostring(model))
        return
    end
    -- 生成前基线：同型号最近的车（若生成点附近原本就有同型号车，则不能把它误当新克隆）
    local okc, bh = ncall("VEHICLE::GET_CLOSEST_VEHICLE", "v3,f32,u64,i32->h", job._x, job._y, job._z, o.locate_radius, model, 70)
    if okc and is_handle(bh) then
        job._before = bh
    end
    job._requested = true
    ncall("STREAMING::REQUEST_MODEL", "u64->", model)
    ncall("STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", job._x, job._y, job._z)
    job._phase = "model"
    job._phase_t = 0
    job.status = "loading_model"
end

local function step_spawn(job, dt)
    local o = job.opts
    local phase = job._phase
    if phase == "model" then
        local head = spawn_is_head(job)
        if head then
            job._head_t = (job._head_t or 0) + dt
        end
        if (job._head_t or 0) >= o.model_timeout then
            finish_job(job, false, "model_timeout", string.format("模型未在 %.1fs 内加载/创建队列持续繁忙: %s", o.model_timeout, tostring(job._model)))
            return
        end
        local ok, loaded = ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", job._model)
        if not (ok and loaded == true) or not head then
            return
        end
        local checked,occupied=ncall("VEHICLE::GET_CLOSEST_VEHICLE","v3,f32,u64,i32->h",job._x,job._y,job._z,o.locate_radius,0,70)
        if not checked or is_handle(occupied) then
            finish_job(job,false,"occupied","spawn area not clear")
            return
        end
        local okc, res = ncall("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", job._model, job._x, job._y, job._z, job._heading)
        if not okc then
            finish_job(job, false, "create_call_error", "VISE::_CREATE_VEHICLE: " .. tostring(res))
            return
        end
        if res == 1 then
            job._phase = "locate"
            job._phase_t = 0
            job._locate_started = job._t
            job._next_poll = 0
            job.status = "locating"
        elseif res == 0 then
            job._queue_busy = (job._queue_busy or 0) + 1
        else
            finish_job(job, false, "create_refused", "VISE::_CREATE_VEHICLE 返回 " .. tostring(res) .. "（队列拒绝，模型可能不是车辆）")
        end
        return
    elseif phase == "locate" then
        if job._t - (job._locate_started or job._t) >= o.locate_timeout then
            local hint = "在生成点附近没有发现新的同型号车辆"
            if job._blocked_by_existing then
                hint = "生成点附近本来就有同型号车（生成前最近车仍是最近车）；换一个空旷位置再试"
            end
            finish_job(job, false, "locate_timeout", string.format("%s（半径 %.1fm，%.1fs）", hint, o.locate_radius, o.locate_timeout))
            return
        end
        if job._t < (job._next_poll or 0) then
            return
        end
        job._next_poll = job._t + 0.08
        local ok, cand = ncall("VEHICLE::GET_CLOSEST_VEHICLE", "v3,f32,u64,i32->h", job._x, job._y, job._z, o.locate_radius, job._model, 70)
        if not (ok and is_handle(cand)) then
            return
        end
        if job._before ~= nil and cand == job._before then
            job._blocked_by_existing = true
            return
        end
        if has_handle_in_registry(cand) then
            return
        end
        local okm, mh = ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", cand)
        if not (okm and norm_u64(mh) == job._model) then
            return
        end
        local okx, ex = ncall("ENTITY::DOES_ENTITY_EXIST", "h->b", cand)
        if not (okx and ex == true) then
            return
        end
        local okv, isv = ncall("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", cand)
        if not (okv and isv == true) then
            return
        end
        local okp, px, py, pz = ncall("ENTITY::GET_ENTITY_COORDS", "h,b->v3", cand, true)
        if not okp or not is_num(px) then
            return
        end
        local ddx, ddy, ddz = px - job._x, py - job._y, pz - job._z
        if math.sqrt(ddx * ddx + ddy * ddy + ddz * ddz) > o.locate_radius then
            return
        end
        -- 认领（写入可审计归属字段；controller 会把它们持久化进 lab20_claim）
        for seat=-1,6 do
            local checked,p=ncall("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",cand,seat)
            if not checked or is_handle(p) then
                finish_job(job,false,"occupied","candidate unsafe")
                return
            end
        end
        job.handle = cand
        job._phase = "settle"
        job._phase_t = 0
        job._settle_left = o.settle_ticks
        job.status = "restoring"
        local c_iso, c_unix = now_iso()
        REGISTRY[cand] = {
            job = job.id, kind = "spawn", model = job._model,
            x = job._x, y = job._y, z = job._z, heading = job._heading,
            snapshot_hash = job._snapshot_hash, plate_token = job._plate_token,
            before = job._before,
            claimed_at = c_iso, claimed_unix = c_unix,
        }
        job._record = REGISTRY[cand]
        ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", cand, true, true)
        if o.place_on_ground then
            ncall("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", cand, true, 0, true)
        end
        ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", cand, job._heading)
        if o.freeze then
            ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", cand, true)
        end
        return
    elseif phase == "settle" then
        local left = (job._settle_left or 0) - 1
        job._settle_left = left
        if left <= 0 then
            plan_restore(job)
        end
        return
    elseif phase == "restore" then
        step_restore(job, dt)
        return
    end
end

-- 公共 API

-- capture(vehicle_handle, opts?) -> snapshot | nil, err
function V.capture(handle, opts)
    if not natives_available() then
        return nil, "vise.native 不可用（不在脚本 tick 内或宿主不支持）"
    end
    if not is_handle(handle) then
        return nil, "无效的车辆 handle（需要 16 字节 VISE handle）"
    end
    local okx, ex = ncall("ENTITY::DOES_ENTITY_EXIST", "h->b", handle)
    if not (okx and ex == true) then
        return nil, "车辆实体不存在（DOES_ENTITY_EXIST=false）"
    end
    local okv, isv = ncall("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", handle)
    if okv and isv ~= true then
        return nil, "这个 handle 不是车辆（IS_ENTITY_A_VEHICLE=false）"
    end
    local ok, snap, err = pcall(capture_impl, handle, opts or {})
    if not ok then
        return nil, "capture 内部错误: " .. tostring(snap)
    end
    if snap == nil then
        return nil, err or "capture 失败"
    end
    return snap
end

-- spawn(snapshot, x, y, z, heading, opts?) -> job
-- 返回的 job 立即可用（done=false 表示待 update 推进）；成功时 job.done == true、job.ok == true、job.handle 可用。
-- heading 用弧度（和 ENTITY::GET_ENTITY_HEADING 一致）。
function V.spawn(snapshot, x, y, z, heading, opts)
    if type(snapshot) ~= "table" then
        return make_failed_job("spawn", "invalid_snapshot", "snapshot 必须是 table")
    end
    if not natives_available() then
        return make_failed_job("spawn", "natives_unavailable", "vise.native 不可用（不在脚本 tick 内或宿主不支持）")
    end
    if not (is_num(x) and is_num(y) and is_num(z)) then
        return make_failed_job("spawn", "invalid_position", "x/y/z 必须是有限数字")
    end
    if heading == nil then heading = 0.0 end
    if not is_num(heading) then
        return make_failed_job("spawn", "invalid_heading", "heading 必须是数字（弧度）")
    end
    local o = normalise_opts("spawn", opts)
    local model = resolve_model_hash(snapshot)
    if not model then
        return make_failed_job("spawn", "missing_model", "snapshot.model.hash / snapshot.model.name 都缺失或无法解析")
    end
    if o.queue == false then
        for _, j in ipairs(JOBS) do
            if j.kind == "spawn" and not j.done then
                return make_failed_job("spawn", "busy", "已有 spawn 作业进行中（opts.queue=false）")
            end
        end
    end
    local job = new_job("spawn", snapshot, o)
    job._x, job._y, job._z, job._heading = x, y, z, heading
    job._model = model
    -- 归属审计字段（认领时写进 REGISTRY；controller 负责持久化到 lab20_claim）
    job._snapshot_hash = V.fingerprint(snapshot)
    job._plate_token = plate_token_of(snapshot)
    job._phase = "queued"
    job.status = "queued"
    JOBS[#JOBS + 1] = job
    return job
end

-- apply_snapshot(handle, snapshot, opts?) -> job
-- 对已有车辆恢复：默认 full（mods/油漆+灯态+车况）；appearance 只 mods/油漆；paint 只补油漆槽。
-- mods 装载是游戏异步队列（_ADD/_REMOVE），需主脚本每 tick 调 update(dt) 推进到 job.done。
function V.apply_snapshot(handle, snapshot, opts)
    if type(snapshot) ~= "table" then
        return make_failed_job("apply", "invalid_snapshot", "snapshot 必须是 table")
    end
    if not natives_available() then
        return make_failed_job("apply", "natives_unavailable", "vise.native 不可用（不在脚本 tick 内或宿主不支持）")
    end
    if not is_handle(handle) then
        return make_failed_job("apply", "invalid_handle", "无效的车辆 handle")
    end
    local okx, ex = ncall("ENTITY::DOES_ENTITY_EXIST", "h->b", handle)
    if not (okx and ex == true) then
        return make_failed_job("apply", "entity_missing", "车辆实体不存在（DOES_ENTITY_EXIST=false）")
    end
    local o = normalise_opts("apply", opts)
    local job = new_job("apply", snapshot, o)
    job.handle = handle
    JOBS[#JOBS + 1] = job
    local okp, err = pcall(plan_restore, job)
    if not okp then
        finish_job(job, false, "internal_error", tostring(err))
    end
    return job
end

-- update(dt)：主脚本每个 on_tick 调用一次；推进所有 QUEUED / RUNNING 的 spawn / apply 作业。
-- 返回仍未完成的作业数。
function V.update(dt)
    if not natives_available() then
        return 0
    end
    dt = tonumber(dt) or 0
    if dt ~= dt or dt < 0 then dt = 0 end
    if dt > 0.25 then dt = 0.25 end

    -- 1) 预加载窗口：最多 3 个 spawn 同时处于 model/locate（下一辆的模型加载与上一辆的恢复重叠）；
    --    提交创建/认领只由队首（spawn_is_head）做，同一时刻只有一辆处于“已创建未认领”。
    local preloading = 0
    for _, j in ipairs(JOBS) do
        if j.kind == "spawn" and not j.done and (j._phase == "model" or j._phase == "locate") then
            preloading = preloading + 1
        end
    end
    for _, j in ipairs(JOBS) do
        if j.kind == "spawn" and not j.done and j._phase == "queued" then
            if preloading >= 3 then
                break
            end
            local okb, err = pcall(spawn_begin, j)
            if not okb then
                finish_job(j, false, "internal_error", tostring(err))
            elseif not j.done then
                preloading = preloading + 1
            end
        end
    end

    -- 2) 推进所有作业
    local pending = 0
    for _, j in ipairs(JOBS) do
        if not j.done then
            if not (j.kind == "spawn" and j._phase == "queued") then
                j._t = j._t + dt
                local ok, err = pcall(step_job_body, j, dt)
                if not ok then
                    finish_job(j, false, "internal_error", tostring(err))
                end
            end
            if not j.done then
                pending = pending + 1
            end
        end
    end
    return pending
end

-- step_job_body: 先做存活检查，再按 kind/phase 分发
step_job_body = function(j, dt)
    local phase = j._phase
    if j.handle and phase ~= "queued" and phase ~= "model" and phase ~= "locate" then
        local okx, ex = ncall("ENTITY::DOES_ENTITY_EXIST", "h->b", j.handle)
        if not (okx and ex == true) then
            finish_job(j, false, "entity_lost", "车辆实体在恢复过程中消失/被删除")
            return
        end
    end
    if j.kind == "spawn" then
        if phase ~= "restore" and j._t >= j.opts.timeout then
            finish_job(j, false, "spawn_timeout", string.format("spawn 超过 %.1fs 未完成（阶段 %s）", j.opts.timeout, tostring(phase)))
            return
        end
        step_spawn(j, dt)
    else
        if phase == "restore" then
            step_restore(j, dt)
        end
    end
end

-- cancel(job)：取消一个还没完成的作业。本版无法真回收，spawn 已认领的实体不会被删除：
-- 保留在 REGISTRY 并标记 orphaned（调用方负责隐藏/冻结并显式写降级态）。
function V.cancel(job)
    if type(job) ~= "table" or job.done then
        return false, "job 不存在或已完成"
    end
    release_model_ref(job)
    if job.kind == "spawn" and job.handle then
        local rec = REGISTRY[job.handle]
        if rec then
            local iso, unix = now_iso()
            rec.orphaned = true
            rec.orphan_reason = "cancelled"
            rec.orphaned_at = iso
            rec.orphaned_unix = unix
        end
    end
    job.done = true
    job.ok = false
    job.status = "cancelled"
    job.error_code = "cancelled"
    job.error = "cancelled by caller"
    job._phase = "done"
    notify_done(job)
    trim_jobs()
    return true, "cancelled_entity_kept"
end

-- release(handle, opts?)：已验证的“停用登记”，**不删除**、**不调用任何 delete/no-longer-needed native**。
--   * 只接受 REGISTRY 中跟踪的 handle（没有 force 绕过；不碰未登记实体）。
--   * 实体已不在（DOES_ENTITY_EXIST=false）→ 清 REGISTRY，返回 true, "already_gone"。
--   * 身份验证失败 → false, "unverified: <why>"，保留登记、不动实体。
--   * 验证通过 → rec.degraded=true 等标记，保留 REGISTRY 与记录，返回 true, "degraded_not_deleted", rec。
--     "degraded_not_deleted" = 实体仍活着；“已回收”不可宣称；调用方负责隐藏/冻结并显式写 DEGRADED。
function V.release(handle, opts)
    opts = opts or {}
    if not natives_available() then
        return false, "natives unavailable"
    end
    if not is_handle(handle) then
        return false, "invalid handle"
    end
    local rec = REGISTRY[handle]
    if not rec then
        return false, "not tracked by garage_vehicle; refusing to touch an unowned handle"
    end
    for _, j in ipairs(JOBS) do
        if j.handle == handle and not j.done then
            release_model_ref(j)
            j.done = true
            j.ok = false
            j.status = "cancelled"
            j.error_code = "released"
            j.error = "released by caller"
            j._phase = "done"
            notify_done(j)
        end
    end
    local okx, ex = ncall("ENTITY::DOES_ENTITY_EXIST", "h->b", handle)
    if not (okx and ex == true) then
        REGISTRY[handle] = nil
        return true, "already_gone"
    end
    local ok, why = V.verify_tracked(handle, rec)
    if not ok then
        return false, "unverified: " .. tostring(why)
    end
    local iso, unix = now_iso()
    rec.degraded = true
    rec.degraded_since = iso
    rec.degraded_since_unix = unix
    rec.released_reason = tostring(opts.reason or "release")
    rec.release_result = "degraded_not_deleted"
    return true, "degraded_not_deleted", rec
end
V.reclaim = V.release
V.delete = V.release
V.degrade = V.release

-- release_all(opts?)：对所有跟踪实体做同样的“已验证停用登记”；返回 count, kept_records[], failed[]。
-- 不删除任何实体；调用方需对 kept_records 做隐藏/冻结并保持登记。
function V.release_all(opts)
    local handles = {}
    for h in pairs(REGISTRY) do handles[#handles + 1] = h end
    local n, kept, failed = 0, {}, {}
    for _, h in ipairs(handles) do
        local ok, why, rec = V.release(h, opts)
        if ok then
            n = n + 1
            if rec then kept[#kept + 1] = rec end
        else
            failed[#failed + 1] = { handle = h, error = tostring(why) }
        end
    end
    return n, kept, failed
end

-- 查询/小工具
function V.is_valid(handle)
    if not natives_available() or not is_handle(handle) then
        return false
    end
    local ok, ex = ncall("ENTITY::DOES_ENTITY_EXIST", "h->b", handle)
    return ok and ex == true
end

function V.is_tracked(handle)
    return handle ~= nil and REGISTRY[handle] ~= nil
end

function V.tracked_handles()
    local out = {}
    for h in pairs(REGISTRY) do out[#out + 1] = h end
    return out
end

-- tracked_update(handle, fields)：认领后由 controller 更新审计字段（快照指纹/车牌标签/当前位置）。
-- 只在 REGISTRY 已有记录时生效；不会创建记录，也不会改 model/kind/job。
function V.tracked_update(handle, fields)
    local rec = REGISTRY[handle]
    if not rec or type(fields) ~= "table" then return false end
    for k, v in pairs(fields) do
        if k ~= "model" and k ~= "kind" and k ~= "job" then rec[k] = v end
    end
    return true
end

function V.tracked_info(handle)
    local rec = REGISTRY[handle]
    if not rec then return nil end
    local out = {}
    for k, v in pairs(rec) do out[k] = v end
    return out
end

-- track_adopted(handle, fields)：热重载/重启后由 controller 在完成 ledger 的
-- handle+型号+坐标+指纹 验证之后，把同一个既有实体重新登记进本模块实例的 REGISTRY。
-- 不会碰未验证的 handle；fields 必须含 model / x / y / z / snapshot_hash。
function V.track_adopted(handle, fields)
    if not is_handle(handle) then return false, "invalid handle" end
    if type(fields) ~= "table" or type(fields.model) ~= "string" then return false, "missing model" end
    local iso, unix = now_iso()
    REGISTRY[handle] = {
        job = nil, kind = "adopted", model = fields.model,
        x = fields.x, y = fields.y, z = fields.z, heading = fields.heading,
        snapshot_hash = fields.snapshot_hash, plate_token = fields.plate_token,
        claimed_at = iso, claimed_unix = unix,
        adopted_at = iso, adopted_unix = unix,
    }
    return true
end

function V.pending_count()
    local n = 0
    for _, j in ipairs(JOBS) do
        if not j.done then n = n + 1 end
    end
    return n
end

function V.jobs()
    local out = {}
    for i, j in ipairs(JOBS) do out[i] = j end
    return out
end

-- model_hash("banshee") 或 model_hash("0x4892...") -> "0x..."（16 位大写十六进制）
function V.model_hash(key)
    if type(key) == "number" then
        return norm_u64(key)
    end
    if type(key) ~= "string" or key == "" then
        return nil
    end
    if string.match(key, "^0[xX]") then
        return norm_u64(key)
    end
    if type(vise) ~= "table" or type(vise.mm3_64) ~= "function" then
        return nil
    end
    local ok, h = pcall(vise.mm3_64, key)
    if not ok then
        return nil
    end
    return norm_u64(h)
end

-- known_model("banshee" | "0x...") -> 内部名, 显示名 | nil
function V.known_model(key)
    local h = V.model_hash(key)
    if not h then
        return nil
    end
    local id = MODEL_NAMES[h]
    if not id then
        return nil
    end
    return id, nil
end

-- summarize(snapshot) -> 一行可读摘要（给日志/UI）
function V.summarize(snap)
    if type(snap) ~= "table" then
        return "(no snapshot)"
    end
    local m = type(snap.model) == "table" and snap.model or {}
    local label = m.display or m.name or m.hash or "?"
    local parts = { tostring(label) }
    if m.name and m.display and m.name ~= m.display then
        parts[#parts + 1] = "(" .. m.name .. ")"
    end
    local sw = {}
    if type(snap.paint) == "table" then
        for _, key in ipairs(PAINT_KEYS) do
            local p = snap.paint[key]
            if type(p) == "table" and p.hex then
                sw[#sw + 1] = key:sub(1, 1) .. ":" .. p.hex
            end
        end
    end
    if #sw > 0 then
        parts[#parts + 1] = table.concat(sw, " ")
    end
    local mods = type(snap.mods) == "table" and snap.mods.installed or {}
    parts[#parts + 1] = string.format("mods=%d", #mods)
    if type(snap.plate) == "table" and snap.plate.type_name then
        parts[#parts + 1] = "plate=" .. snap.plate.type_name
    end
    return table.concat(parts, " · ")
end
--[[
Gallery30 V2.1 — 30 槽位表 / 分槽记录编解码 / 存储事务 / 车辆就绪校验（草稿，root 整合用）

定位：纯数据层 + vise.storage 封装，不注册 on_tick、不 spawn、不调用游戏 native。
     可以直接被 require（若放 scripts/lib）或在 build.py 里拼进 single20.luau（把结尾 return Slots 去掉）。
     默认存储后端 = vise.storage；自测时用 Slots.use_store(mock) 换成内存后端（见文件尾部 _selftest）。

设计依据（务必对照 scale-plan.md 的“证据”一节）：
  * VISE 0.9.5 plugins/luau/src/{storage.hpp,luau_config.hpp,plugin.cpp,storage.cpp}：
      - 一次 vise.storage.set 的值：<= 1024 nodes（标量/表/数组各算 1，表键不算）、嵌套 <= 8、单字符串 <= 16 KiB；
        数组必须连续 1..N，不能混用字符串键与数字键，数字必须有限，字符串不能含 NUL。
      - 整个脚本存储文件：默认 <= 64 KiB（[luau] max_storage_bytes，4 KiB..1 MiB）；<= 256 个 key；key 1..128 字节。
      - set 的原子性是“单 key”：校验 -> 复制整表 -> 整个文件序列化 -> 临时文件 + 原子替换 -> 成功后才更新内存并返回 true。
        多 key 之间没有事务：所以本模块让“每个槽位记录”本身就是提交单元，跨槽位操作用 g30:tx 日志恢复。
      - 存储文件读不出/损坏/超 max_storage_bytes：VISE 会把该脚本存储冻结为只读（set 一律 false，文件保留）。
        所以 get 为 nil 不能当“空库”：先用 g30:probe 探写，再决定 fresh / init / read-only。
  * 实测单车快照（work/lab/scripts/.data/single20.json，Emerus，mods=142）：
      slim 快照 355 nodes / 4565 bytes；30 份塞一个 key 需要约 10,650 nodes（超 1024 上限），
      分开存 30 个 key 又约 137 KB（超 64 KiB）。本模块把记录压到约 35 nodes / ~1568 bytes：

      record 字段（parked）：
        v=2, st="parked", rid, t, model="0x...", name, mods="hex8*N",
        paint={p,s,m,t, rgb="RRGGBB;..."}（p=primary s=secondary m=pearlescent t=tertiary，0 表示无）,
        cond={dirt,idirt,mud,eh,bh,ph,cb,er,wc,roof,rs,burst="<胎号数字串>"},
        lights={on=<21位 bitmask>, flag=<21位 bitmask>},
        plate=<type int>, fit={rest=<相对地板 z 偏移>, src="legacy|film|park|auto"}, chk=<fnv1a32>
      hold 记录：{v=2, st="hold", rid, t, op="park"}（占位，小、可丢弃；失败/重启后清掉）
      meta：g30:meta = {v=2, schema, site, cap=30, floor=28, gen, inst, t, chk}
      tx：  g30:tx   = {v=2, op="move"|"take", from, to, rid, t, chk}
      slot key：g30:slot:<site>:<L01..L15|R01..R15>

实测（tools/budget.py，当前 single20.json）：35 nodes / 1568 B；30 槽 + meta = 47,842 B（64 KiB 的 73.0%），
留 17,694 B 给 tx/hold/波动；保留旧 lab20_snapshot 时 52,425 B（80.0%）。一个 key 打包 30 条 = 1083 nodes > 1024（已证伪）。

注意：槽位表来自 outputs/Gallery30-Straight/Slots.json（L01..L15 / R01..R15，pitch 6.5，x=±7.4，y=-45.5..45.5，
      yaw 左 -90° / 右 +90°）。R02 = (3257.4, -1589, 28.272, +pi/2)，与单车 controller 的 bay 完全一致。
]]

local Slots = {}

-- ============================================================================
-- 0. 常量
-- ============================================================================
Slots.VERSION = "gallery30.slots.v2"
Slots.SCHEMA = "gallery30.slots.v2"
Slots.RECORD_V = 2
Slots.SITE = "city"
Slots.CAPACITY = 30
Slots.FLOOR_Z = 28
Slots.NS = "g30:"
Slots.META_KEY = "g30:meta"
Slots.TX_KEY = "g30:tx"
Slots.PROBE_KEY = "g30:probe"
Slots.SLOT_PREFIX = "g30:slot:city:"
Slots.LEGACY_KEY = "lab20_snapshot"       -- 旧单车 controller 的 key（只在迁移时读，不新写、不自动删）
Slots.DEPOSIT_KEY = "g30:deposit"          -- V2.4：首次存车事务的待恢复记录（只在本 profile 内）
Slots.LOAN_KEY = "city_loan_v240"           -- V2.4：单车借出记录（新 profile 的独立 key）
Slots.LEGACY_LOAN_KEY = "city_loan_v220"    -- V2.3.3 迁移过来的旧借出记录（只读一次）
Slots.GATE_EXPORT = "g30.gate"            -- 给 studio.luau 的只读门：vise.exports.provide("g30.gate", fn)

-- 来自 VISE 0.9.5 源码的静态上限（真实环境由 storage_probe.luau 复核）
Slots.LIMITS = {
    store_bytes = 65536,      -- 默认；[luau] max_storage_bytes 可调 4096..1048576（两馆前需要 >= 131072）
    value_nodes = 1024,
    string_bytes = 16384,
    depth = 8,
    keys = 256,
    key_bytes = 128,
}

-- 大厅与槽位（坐标全为世界坐标；y 轴沿走廊，入口在南端 y=-1599 一带）
Slots.HALL = { cx = 3250, cy = -1550, floor = 28, half_x = 13.5, half_y = 54.5, z_lo = 24.0, z_hi = 34.0 }

-- 验收容差（沿用 reference/film 的 30 车实测口径 + 本方案新增）
Slots.TOL = {
    xy = 0.15,        -- |dx|, |dy| 上限（film 实测 0.002）
    z = 0.035,        -- |z - (floor+rest)| 上限（reference/film/fleet.luau 的 0.035）
    heading_cos = 0.995,
    body_health = 0.999,
    health_eps = 0.02,
    -- low = (settle_or_target_z - floor) + model_min_z。reference/film/heights.txt 的 30 车实测 low ∈ [-0.162, +0.014]。
    low_min = -0.20,  -- 低于此值视为“陷进地板/车高记录错误”
    low_max = 0.04,   -- 高于此值视为“悬浮”，需要 settle 或拒绝
    settle_low_max = 0.30, -- 允许原地松冻结落下的最大悬浮量（落距 <= 约 0.33 m）
    drop_max = 0.34,
    rest_min = 0.05,
    rest_max = 2.20,
    max_settle_seconds = 1.6,
}

-- 车高实测表：reference/film/heights.txt / verify.log（30 款车各一次实测；只作 seed 初值与回归基线，
-- 绝不当“全局固定车高”。运行时以每条记录自己的 fit.rest 为准，并用模型尺寸 low 带 + 车身血量复核。）
Slots.FILM_REST = {
    emerus = 0.272, italirsx = 0.353, thrax = 0.305, tempesta = 0.316, zorrusso = 0.544,
    comet7 = 0.396, coquette4 = 0.270, growler = 0.322, cheetah2 = 0.575, infernus2 = 0.522,
    dominator7 = 0.423, gauntlet4 = 0.373, banshee = 0.587, coquette2 = 0.283, baller8 = 0.626,
    cavalcade3 = 0.601, jubilee = 0.553, dubsta = 0.547, patriot3 = 0.692, kamacho = 0.683,
    contender = 1.219, riata = 0.634, yosemite = 0.592, bison = 0.528, astron = 0.383,
    toros = 0.434, windsor2 = 0.444, paragon = 0.367, neon = 0.626, drafter = 0.498,
}
Slots.FILM_MODELS = {
    "emerus", "italirsx", "thrax", "tempesta", "zorrusso", "comet7", "coquette4", "growler",
    "cheetah2", "infernus2", "dominator7", "gauntlet4", "banshee", "coquette2", "baller8",
    "cavalcade3", "jubilee", "dubsta", "patriot3", "kamacho", "contender", "riata", "yosemite",
    "bison", "astron", "toros", "windsor2", "paragon", "neon", "drafter",
}

-- ============================================================================
-- 1. 静态目录（必须与 source.luau 一致；controller 启动时调 Slots.check_catalogs(V) 断言）
-- ============================================================================
local PAINT_KEYS = { "primary", "secondary", "pearlescent", "tertiary" }
local PAINT_SHORT = { primary = "p", secondary = "s", pearlescent = "m", tertiary = "t" }
local PAINT_SLOTS = {
    primary = 0xFDB508CB, secondary = 0x96853611, pearlescent = 0x32A87BF6, tertiary = 0x5A3D8325,
}
local PAINT_NAMES = {
    primary = "PAINT1_COLOUR", secondary = "PAINT2_COLOUR",
    pearlescent = "PAINT_SECONDARY", tertiary = "PAINT3_COLOUR",
}
-- 21 个灯光组：顺序即 bitmask 位序。hash/volatile 与 source.luau 的 LIGHT_GROUPS 对齐。
local LIGHT_GROUPS = {
    { hash = 0xC6A2C4F2, name = "headlights" }, { hash = 0xE3A0BAC9, name = "fullbeam" },
    { hash = 0x3EDD8F5C, name = "aux_drl" }, { hash = 0xBD3F844B, name = "interior" },
    { hash = 0x6D5BC0DC, name = "brake", volatile = true },
    { hash = 0xE91D4563, name = "indicator_left", volatile = true },
    { hash = 0xF9C8D7FC, name = "indicator_right", volatile = true },
    { hash = 0x5D24F2B3, name = "taxi" }, { hash = 0x45497C0D, name = "group_45497C0D" },
    { hash = 0x82C20DEF, name = "group_82C20DEF" }, { hash = 0x964DEABD, name = "group_964DEABD" },
    { hash = 0x557DF5F6, name = "group_557DF5F6" }, { hash = 0x6AD8E078, name = "group_6AD8E078" },
    { hash = 0xC933E605, name = "group_C933E605" }, { hash = 0x9A7EC23C, name = "group_9A7EC23C" },
    { hash = 0x7D431096, name = "group_7D431096" }, { hash = 0x46772250, name = "group_46772250" },
    { hash = 0x2A4E5201, name = "group_2A4E5201" }, { hash = 0xA9C5BA9E, name = "group_A9C5BA9E" },
    { hash = 0xE8752627, name = "group_E8752627" }, { hash = 0x3C4FC2DA, name = "group_3C4FC2DA" },
}
local ROOF_NAMES = { [0] = "raised", [1] = "lowering", [2] = "lowered", [3] = "raising" }
local GROUP_INDEX = {}
for i, g in ipairs(LIGHT_GROUPS) do GROUP_INDEX[g.name] = i end

Slots.PAINT_KEYS = PAINT_KEYS
Slots.LIGHT_GROUPS = LIGHT_GROUPS

-- 与 V（source.luau 的 module table）对齐检查；返回 ok, errs[]
function Slots.check_catalogs(V)
    local errs = {}
    if type(V) ~= "table" then return false, { "V missing" } end
    for _, k in ipairs(PAINT_KEYS) do
        local a = V.PAINT_SLOTS and V.PAINT_SLOTS[k]
        if a ~= PAINT_SLOTS[k] then errs[#errs + 1] = "paint slot " .. k .. " " .. tostring(a) .. " ~= " .. tostring(PAINT_SLOTS[k]) end
    end
    local vg = type(V.LIGHT_GROUPS) == "table" and V.LIGHT_GROUPS or {}
    if #vg ~= #LIGHT_GROUPS then errs[#errs + 1] = "light group count " .. tostring(#vg) .. " ~= " .. tostring(#LIGHT_GROUPS) end
    for i, g in ipairs(LIGHT_GROUPS) do
        local o = vg[i]
        if type(o) ~= "table" or o.hash ~= g.hash or o.name ~= g.name or (o.volatile == true) ~= (g.volatile == true) then
            errs[#errs + 1] = "light group " .. i .. " mismatch"
        end
    end
    return #errs == 0, errs
end

-- ============================================================================
-- 2. 槽位表：L01..L15（x=3242.6, yaw=-pi/2），R01..R15（x=3257.4, yaw=+pi/2）
--    y = -1595.5 + (row-1)*6.5  ->  R02: (3257.4, -1589, yaw=+pi/2)
-- ============================================================================
local SLOTS, BY_ID = {}, {}
for row = 1, 15 do
    local y = -1595.5 + (row - 1) * 6.5
    local l = { id = string.format("L%02d", row), index = #SLOTS + 1, side = "L", row = row, x = 3250 - 7.4, y = y, hd = -math.pi / 2 }
    SLOTS[#SLOTS + 1] = l
    BY_ID[l.id] = l
    local r = { id = string.format("R%02d", row), index = #SLOTS + 1, side = "R", row = row, x = 3250 + 7.4, y = y, hd = math.pi / 2 }
    SLOTS[#SLOTS + 1] = r
    BY_ID[r.id] = r
end
-- 生成/入场优先序：靠入口（南端 row 1）先出现；同排先左后右
local ORDER = {}
for row = 1, 15 do
    ORDER[#ORDER + 1] = string.format("L%02d", row)
    ORDER[#ORDER + 1] = string.format("R%02d", row)
end
Slots.SLOTS = SLOTS
Slots.BY_ID = BY_ID
Slots.ORDER = ORDER
Slots.R02 = BY_ID["R02"]

function Slots.slot(id) return BY_ID[id] end
function Slots.slot_key(id) return Slots.SLOT_PREFIX .. tostring(id) end
function Slots.is_slot_key(k)
    return type(k) == "string" and string.sub(k, 1, #Slots.SLOT_PREFIX) == Slots.SLOT_PREFIX
end
function Slots.key_slot(k) return string.sub(k, #Slots.SLOT_PREFIX + 1) end

-- 与 studio.luau 的进馆判定同一口径（|x-3250|<13.5, |y+1550|<54.5, |z-29|<5）
function Slots.in_hall(x, y, z, hall)
    hall = hall or Slots.HALL
    return math.abs(x - hall.cx) < hall.half_x and math.abs(y - hall.cy) < hall.half_y
        and z > hall.z_lo and z < hall.z_hi
end

-- ============================================================================
-- 3. 基础工具
-- ============================================================================
local function is_finite(n) return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge end
local function round(n, digits)
    local m = 10 ^ (digits or 0)
    return math.floor(n * m + 0.5) / m
end
Slots.round = round

local HEX = "0123456789abcdef"
local function hex8(n)
    n = math.floor(n) % 4294967296
    local out = {}
    for i = 1, 8 do
        local b = n % 16
        out[8 - i + 1] = string.sub(HEX, b + 1, b + 1)
        n = (n - b) / 16
    end
    return table.concat(out)
end
Slots.hex8 = hex8

-- FNV-1a 32-bit（用 bit32，纯函数；只防记录被截断/手改/拼错，不是安全校验）
local function fnv1a32(text)
    local h = 2166136261
    for i = 1, #text do
        h = bit32.bxor(h, string.byte(text, i))
        -- h * 16777619 (0x01000193) mod 2^32，避免超过 2^53 的乘法
        h = bit32.band(bit32.lshift(h, 24) + bit32.lshift(h, 8) + bit32.lshift(h, 7)
            + bit32.lshift(h, 4) + bit32.lshift(h, 1) + h)
    end
    return h
end
Slots.fnv1a32 = fnv1a32

-- 时间：VISE 沙箱没有 os 全局，用 vise.time.now()；离线自测显式传 t。
function Slots.now()
    if type(vise) == "table" and type(vise.time) == "table" and type(vise.time.now) == "function" then
        local ok, t = pcall(vise.time.now)
        if ok and is_finite(t) then return math.floor(t) end
    end
    return 1780000000
end

local RID_SEQ = 0
function Slots.new_rid(kind)
    RID_SEQ = RID_SEQ + 1
    return string.format("%s-%x-%x", kind or "r", Slots.now() % 0x7FFFFFFF, RID_SEQ)
end

-- ============================================================================
-- 4. 存储后端（默认 vise.storage；自测时可替换）
--    约定：get(key) -> value|nil；keys() -> array|nil；set(key,value) -> ok, err；remove(key) -> ok, err
--    set 的 err 区分 "limit:..."（校验抛错：节点/深度/字符串/类型）与 "write_failed"（返回 false）。
-- ============================================================================
local DEFAULT_STORE = {
    get = function(key)
        local ok, v = pcall(vise.storage.get, key)
        if ok then return v end
        return nil
    end,
    set = function(key, value)
        local ok, res = pcall(vise.storage.set, key, value)
        if not ok then return false, "limit:" .. tostring(res) end
        if res ~= true then return false, "write_failed" end
        return true
    end,
    remove = function(key)
        local ok, res = pcall(vise.storage.remove, key)
        if not ok then return false, "remove:" .. tostring(res) end
        return res == true, "remove_failed"
    end,
    keys = function()
        local ok, ks = pcall(vise.storage.keys)
        if ok and type(ks) == "table" then return ks end
        return nil
    end,
}
Slots.DEFAULT_STORE = DEFAULT_STORE
Slots.store = DEFAULT_STORE
function Slots.use_store(s) Slots.store = s or DEFAULT_STORE end

-- 深拷贝（记录只含纯 table/标量；避免调用方/缓存共享引用）
local function copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = copy(x) end
    return out
end
Slots.copy = copy

-- 与 VISE 相同的 node 计数：每个标量/表/数组各 1，表键不算（plugin.cpp lua_to_data_value 的 ++nodes）
local function count_nodes(v)
    if type(v) == "table" then
        local n = 1
        for _, x in pairs(v) do n = n + count_nodes(x) end
        return n
    elseif v == nil then
        return 0
    end
    return 1
end
Slots.count_nodes = count_nodes

local function count_depth(v)
    if type(v) ~= "table" then return 1 end
    local d = 0
    for _, x in pairs(v) do
        local c = count_depth(x)
        if c > d then d = c end
    end
    return 1 + d
end
Slots.count_depth = count_depth

-- ============================================================================
-- 5. 记录编解码
-- ============================================================================
-- canonical(r): 只用于 chk。字段顺序固定；缺省值统一成固定写法。
local function canonical(r)
    local p = type(r.paint) == "table" and r.paint or {}
    local c = type(r.cond) == "table" and r.cond or {}
    local l = type(r.lights) == "table" and r.lights or {}
    local f = type(r.fit) == "table" and r.fit or {}
    return table.concat({
        tostring(r.v or ""), tostring(r.st or ""), tostring(r.rid or ""), tostring(r.t or ""),
        tostring(r.model or ""), tostring(r.name or ""), tostring(r.mods or ""),
        tostring(p.p or 0), tostring(p.s or 0), tostring(p.m or 0), tostring(p.t or 0), tostring(p.rgb or ""),
        tostring(c.dirt or ""), tostring(c.idirt or ""), tostring(c.mud or ""),
        tostring(c.eh or ""), tostring(c.bh or ""), tostring(c.ph or ""),
        tostring(c.cb ~= nil and tostring(c.cb) or ""), tostring(c.er ~= nil and tostring(c.er) or ""),
        tostring(c.wc or ""), tostring(c.roof ~= nil and tostring(c.roof) or ""),
        tostring(c.rs or ""), tostring(c.burst or ""),
        tostring(l.on or 0), tostring(l.flag or 0),
        tostring(r.plate or ""), tostring(f.rest or ""), tostring(f.src or ""),
    }, "|")
end
Slots.canonical = canonical
Slots.record_chk = function(r) return fnv1a32(canonical(r)) end

local function canonical_meta(m)
    return table.concat({ tostring(m.v or ""), tostring(m.schema or ""), tostring(m.site or ""), tostring(m.cap or ""),
        tostring(m.floor or ""), tostring(m.gen or ""), tostring(m.inst or ""), tostring(m.t or "") }, "|")
end
local function canonical_tx(x)
    return table.concat({ tostring(x.v or ""), tostring(x.op or ""), tostring(x.from or ""), tostring(x.to or ""),
        tostring(x.rid or ""), tostring(x.t or "") }, "|")
end
Slots.tx_chk = function(x) return fnv1a32(canonical_tx(x)) end

local function rgb_hex(entry)
    if type(entry) ~= "table" then return "" end
    local r, g, b = entry.r, entry.g, entry.b
    if type(entry.rgb) == "table" then r, g, b = entry.rgb[1], entry.rgb[2], entry.rgb[3] end
    if not (is_finite(r) and is_finite(g) and is_finite(b)) then return "" end
    return hex8(r):sub(7, 8) .. hex8(g):sub(7, 8) .. hex8(b):sub(7, 8)
end

local function fuel_rest_from(snap, opts)
    local rest = opts.rest
    if rest == nil and type(snap.fit) == "table" then rest = snap.fit.rest end
    if rest == nil and type(snap.model) == "table" and type(snap.model.name) == "string" then
        rest = Slots.FILM_REST[snap.model.name]
        if rest ~= nil then opts.src = opts.src or "film" end
    end
    return rest
end

-- record_from_capture(snap, opts) -> rec | nil, err
-- snap 可以是 V.capture() 的完整快照，也可以是旧 slim 快照（lab20_snapshot）；opts:
--   slot (仅用于日志/id), rid (缺省生成), rest (相对地板 z；缺省从 snap.fit.rest 或 FILM_REST[model.name] 取),
--   src ("legacy"|"film"|"park"|"auto"|...), now, t
function Slots.record_from_capture(snap, opts)
    opts = opts or {}
    if type(snap) ~= "table" then return nil, "snapshot must be a table" end
    local m = snap.model
    if type(m) ~= "table" or type(m.hash) ~= "string" then return nil, "model.hash missing" end
    local model_hash = string.upper(m.hash):gsub("^0X", "0x")
    local hexbody = string.match(model_hash, "^0x(%x+)$")
    if not hexbody or #hexbody < 1 or #hexbody > 16 then return nil, "model.hash not a hex u64 string" end
    local mods = snap.mods
    if type(mods) ~= "table" or mods.ok ~= true then return nil, "mods.ok ~= true (snapshot incomplete)" end
    if type(mods.installed) ~= "table" or #mods.installed == 0 then return nil, "mods.installed empty (refuse to save a snapshot that would strip mods)" end
    local seen, pieces = {}, {}
    for _, h in ipairs(mods.installed) do
        if not is_finite(h) or h <= 0 or h >= 4294967295 or math.floor(h) ~= h then
            return nil, "mods.installed has invalid item hash: " .. tostring(h)
        end
        if not seen[h] then
            seen[h] = true
            pieces[#pieces + 1] = hex8(h)
        end
    end
    local mods_s = table.concat(pieces)
    if #mods_s > Slots.LIMITS.string_bytes then return nil, "mods string exceeds 16 KiB" end

    local src_paint = type(snap.paint) == "table" and snap.paint or {}
    local paint, rgbs = { p = 0, s = 0, m = 0, t = 0 }, {}
    for _, k in ipairs(PAINT_KEYS) do
        local entry = src_paint[k]
        local item = type(entry) == "table" and entry.item or nil
        if is_finite(item) and item > 0 and item < 4294967295 then
            paint[PAINT_SHORT[k]] = math.floor(item)
        end
        rgbs[#rgbs + 1] = rgb_hex(entry)
    end
    paint.rgb = table.concat(rgbs, ";")

    local sc = type(snap.condition) == "table" and snap.condition or {}
    if not is_finite(sc.body_health) then
        -- 旧 slim 快照/完整 capture 在正常路径都有 body_health；没有就不允许保存（无法核对血量）
        return nil, "condition.body_health missing"
    end
    local burst = ""
    if type(sc.tyres_burst) == "table" then
        local ids = {}
        for _, i in ipairs(sc.tyres_burst) do
            if is_finite(i) and i >= 0 and i <= 7 and math.floor(i) == i then ids[#ids + 1] = tostring(math.floor(i)) end
        end
        table.sort(ids)
        burst = table.concat(ids)
    end
    local cond = {
        dirt = round(is_finite(sc.dirt) and sc.dirt or 0, 4),
        idirt = round(is_finite(sc.interior_dirt) and sc.interior_dirt or 0, 4),
        mud = round(is_finite(sc.mud) and sc.mud or 0, 4),
        eh = round(is_finite(sc.engine_health) and sc.engine_health or 1, 3),
        bh = round(is_finite(sc.body_health) and sc.body_health or 1, 3),
        ph = round(is_finite(sc.petrol_tank_health) and sc.petrol_tank_health or 1, 3),
        cb = sc.tyres_can_burst ~= false,
        er = sc.engine_running == true,
        wc = is_finite(sc.wheel_count) and math.floor(sc.wheel_count) or 4,
        roof = sc.has_roof ~= false,
        rs = is_finite(sc.roof_state) and math.floor(sc.roof_state) or 0,
        burst = burst,
    }

    local on, flag = 0, 0
    local lg = type(snap.lights) == "table" and snap.lights.groups or nil
    if type(lg) == "table" then
        local by_name = {}
        for _, g in ipairs(lg) do if type(g) == "table" and type(g.name) == "string" then by_name[g.name] = g end end
        for i, sg in ipairs(LIGHT_GROUPS) do
            local g = by_name[sg.name]
            if type(g) == "table" then
                if g.on == true then on = on + 2 ^ (i - 1) end
                if g.flag == true then flag = flag + 2 ^ (i - 1) end
            end
        end
    end

    local rest = fuel_rest_from(snap, opts)
    local fit_src = opts.src
    if not is_finite(rest) then
        rest, fit_src = nil, nil       -- 允许无 fit 的记录；加载端按 fit_plan 用模型尺寸 settle 或拒绝
    else
        rest = round(rest, 3)
        if rest < Slots.TOL.rest_min or rest > Slots.TOL.rest_max then return nil, "fit.rest out of range: " .. tostring(rest) end
        fit_src = fit_src or "park"
    end

    local now = opts.now or opts.t or Slots.now()
    local rec = {
        v = Slots.RECORD_V, st = "parked",
        rid = opts.rid or Slots.new_rid("rec"),
        t = math.floor(now),
        model = model_hash,
        name = type(m.name) == "string" and m.name or "",
        mods = mods_s,
        paint = paint, cond = cond,
        lights = { on = on, flag = flag },
        plate = is_finite(snap.plate and snap.plate.type) and math.floor(snap.plate.type) or 0,
    }
    if rest ~= nil then rec.fit = { rest = rest, src = fit_src or "park" } end
    rec.chk = fnv1a32(canonical(rec))

    local ok, err = Slots.validate_record(rec)
    if not ok then return nil, "record validation: " .. tostring(err) end
    local n, d = count_nodes(rec), count_depth(rec)
    if n > Slots.LIMITS.value_nodes then return nil, "record nodes " .. n .. " > 1024" end
    if d > Slots.LIMITS.depth then return nil, "record depth " .. d .. " > 8" end
    return rec
end

  -- validate_record(rec) -> ok, err；只做结构/值域/校验和，不访问存储
  -- Structural scans are never cached. Reuse the hash only for identical content.
  local VALIDATED = setmetatable({}, { __mode = "k" })
  function Slots.validate_record(rec, opts)
      if type(rec) ~= "table" then return false, "not a table" end
    if rec.v ~= Slots.RECORD_V then return false, "unsupported v=" .. tostring(rec.v) end
    if type(rec.rid) ~= "string" or #rec.rid < 1 or #rec.rid > 64 then return false, "bad rid" end
    if not is_finite(rec.t) then return false, "bad t" end
    if rec.st == "hold" then
        if rec.op ~= "park" then return false, "bad hold.op" end
        return true
    end
    if rec.st ~= "parked" then return false, "bad st=" .. tostring(rec.st) end
    if type(rec.model) ~= "string" or not string.match(rec.model, "^0x%x+$") or #rec.model > 18 then return false, "bad model" end
    if type(rec.name) ~= "string" or #rec.name > 64 then return false, "bad name" end
    if type(rec.mods) ~= "string" or #rec.mods == 0 or #rec.mods % 8 ~= 0 or #rec.mods > Slots.LIMITS.string_bytes then return false, "bad mods" end
    if string.match(rec.mods, "[^0-9a-f]") then return false, "bad mods hex" end
    local p = rec.paint
    if type(p) ~= "table" then return false, "bad paint" end
    for _, k in ipairs({ "p", "s", "m", "t" }) do
        local x = p[k]
        if not is_finite(x) or x < 0 or x >= 4294967295 or math.floor(x) ~= x then return false, "bad paint." .. k end
    end
    if type(p.rgb) ~= "string" or #p.rgb > 40 then return false, "bad paint.rgb" end
    local c = rec.cond
    if type(c) ~= "table" then return false, "bad cond" end
    for _, k in ipairs({ "dirt", "idirt", "mud" }) do
        if not is_finite(c[k]) or c[k] < 0 or c[k] > 1.0001 then return false, "bad cond." .. k end
    end
    for _, k in ipairs({ "eh", "bh", "ph" }) do
        if not is_finite(c[k]) or c[k] < 0 or c[k] > 10 then return false, "bad cond." .. k end
    end
    if type(c.cb) ~= "boolean" or type(c.er) ~= "boolean" or type(c.roof) ~= "boolean" then return false, "bad cond bools" end
    if not is_finite(c.wc) or c.wc < 0 or c.wc > 12 or math.floor(c.wc) ~= c.wc then return false, "bad cond.wc" end
    if not is_finite(c.rs) or c.rs < 0 or c.rs > 3 or math.floor(c.rs) ~= c.rs then return false, "bad cond.rs" end
    if type(c.burst) ~= "string" or #c.burst > 8 or string.match(c.burst, "[^0-7]") then return false, "bad cond.burst" end
    local l = rec.lights
    if type(l) ~= "table" or not is_finite(l.on) or not is_finite(l.flag) then return false, "bad lights" end
    if l.on < 0 or l.on >= 2 ^ #LIGHT_GROUPS or l.flag < 0 or l.flag >= 2 ^ #LIGHT_GROUPS then return false, "lights mask out of range" end
    if not is_finite(rec.plate) or rec.plate < 0 or rec.plate > 15 or math.floor(rec.plate) ~= rec.plate then return false, "bad plate" end
    if rec.fit ~= nil then
        if type(rec.fit) ~= "table" or not is_finite(rec.fit.rest) then return false, "bad fit" end
        if rec.fit.rest < Slots.TOL.rest_min or rec.fit.rest > Slots.TOL.rest_max then return false, "fit.rest out of range" end
        if type(rec.fit.src) ~= "string" or #rec.fit.src > 12 then return false, "bad fit.src" end
    end
      if opts and opts.skip_chk then return true end
      local payload = canonical(rec)
      local hit = VALIDATED[rec]
      if not hit or hit.payload ~= payload or hit.chk ~= rec.chk then
          if rec.chk ~= fnv1a32(payload) then return false, "chk mismatch" end
      end
      VALIDATED[rec] = {payload=payload,chk=rec.chk}
      return true
end

-- expand(rec, slot_id) -> runtime snapshot：形状与 V.capture()/slim snapshot 相同，可直接给 V.spawn / plan_restore / 校验。
-- 多出来的字段：fit{rest,src} 与 g30{rid,slot,t}；不参与 V.* 的恢复逻辑。
function Slots.expand(rec, slot_id)
    local ok, err = Slots.validate_record(rec)
    if not ok or rec.st ~= "parked" then return nil, err or "not parked" end
    local mods_s = rec.mods
    local installed = {}
    for i = 1, #mods_s, 8 do installed[#installed + 1] = tonumber(string.sub(mods_s, i, i + 7), 16) end
    local p = rec.paint
    local rgb_parts = {}
    for part in string.gmatch(p.rgb .. ";", "([^;]*);") do rgb_parts[#rgb_parts + 1] = part end
    local paint = {}
    for i, k in ipairs(PAINT_KEYS) do
        local item = p[PAINT_SHORT[k]]
        if item and item > 0 then
            local e = {
                slot = PAINT_SLOTS[k], slot_name = PAINT_NAMES[k], item = item,
            }
            local hx = rgb_parts[i]
            if type(hx) == "string" and #hx == 6 then
                local r, g, b = tonumber(hx:sub(1, 2), 16), tonumber(hx:sub(3, 4), 16), tonumber(hx:sub(5, 6), 16)
                if r and g and b then
                    e.r, e.g, e.b = r, g, b
                    e.rgb = { r, g, b }
                    e.hex = string.format("#%02X%02X%02X", r, g, b)
                end
            end
            paint[k] = e
        end
    end
    local c = rec.cond
    local burst = {}
    for ch in string.gmatch(c.burst, "%d") do burst[#burst + 1] = tonumber(ch) end
    local groups = {}
    for i, sg in ipairs(LIGHT_GROUPS) do
        local bit = 2 ^ (i - 1)
        groups[i] = {
            hash = sg.hash, name = sg.name,
            on = (math.floor(rec.lights.on / bit) % 2) == 1,
            flag = (math.floor(rec.lights.flag / bit) % 2) == 1,
            volatile = sg.volatile == true,
        }
    end
    return {
        schema = "gallery30.slot.expanded.v2",
        model = { hash = rec.model, name = rec.name ~= "" and rec.name or nil, hash_source = "g30.record" },
        mods = { ok = true, installed = installed, source = "g30.record" },
        paint = paint,
        lights = { groups = groups, source = "g30.record" },
        condition = {
            dirt = c.dirt, interior_dirt = c.idirt, mud = c.mud,
            engine_health = c.eh, body_health = c.bh, petrol_tank_health = c.ph,
            tyres_can_burst = c.cb, engine_running = c.er, wheel_count = c.wc,
            has_roof = c.roof, roof_state = c.rs, roof_state_name = ROOF_NAMES[c.rs],
            tyres_burst = burst,
        },
        plate = { type = rec.plate, type_name = ({ "front_and_back", "front", "back", "none" })[rec.plate + 1],
                  style_in_mods = true, text_readable = false, text_restorable = false },
        fit = rec.fit and copy(rec.fit) or nil,
        g30 = { rid = rec.rid, slot = slot_id, t = rec.t },
        parked = true,
    }
end

-- 校验运行时结果（README：READY 不能只比 model+mods）
-- verify(rec, live, pos, opts) -> ok, errs[], stats
--   live : 活车 V.capture() 的结果
--   pos  : { x, y, z, heading, body_health?, minz? }（controller 从 native 读；minz 可选）
--   opts : { slot = slotDef, tol = 覆盖容差, skip_health = true }
function Slots.verify(rec, live, pos, opts)
    opts = opts or {}
    local tol = opts.tol or Slots.TOL
    local errs, wait = {}, {}
    local exp, eerr = Slots.expand(rec, opts.slot and opts.slot.id or nil)
    if not exp then return false, { "invalid record: " .. tostring(eerr) } end
    if type(live) ~= "table" or type(live.model) ~= "table" then return false, { "capture missing" } end
    local function bad(s) errs[#errs + 1] = s end
    local function _soft(s) wait[#wait + 1] = s end

    -- 1) 型号
    if type(live.model.hash) ~= "string" or string.upper(live.model.hash) ~= string.upper(exp.model.hash) then
        bad("model.hash " .. tostring(live.model.hash) .. " ~= " .. exp.model.hash)
    end
    -- 2) mods 集合（顺序无关；重复/缺失都算失败）
    local lm = live.mods
    if type(lm) ~= "table" or lm.ok ~= true or type(lm.installed) ~= "table" then
        bad("mods unreadable (ok~=true)")
    else
        local a, b, da = {}, {}, false
        for _, h in ipairs(exp.mods.installed) do a[h] = true end
        for _, h in ipairs(lm.installed) do
            if b[h] then da = true end
            b[h] = true
        end
        local miss, extra = 0, 0
        for h in pairs(a) do if not b[h] then miss = miss + 1 end end
        for h in pairs(b) do if not a[h] then extra = extra + 1 end end
        if miss > 0 or extra > 0 or da then
            bad(string.format("mods missing=%d extra=%d duplicate=%s", miss, extra, tostring(da)))
        end
    end
    -- 3) 油漆槽 item
    local lp = type(live.paint) == "table" and live.paint or {}
    for _, k in ipairs(PAINT_KEYS) do
        local e = exp.paint[k]
        local got = type(lp[k]) == "table" and lp[k].item or nil
        if e then
            if got ~= e.item then bad(string.format("paint.%s item got=%s want=%s", k, tostring(got), tostring(e.item))) end
        elseif got ~= nil then
            bad(string.format("paint.%s extra item=%s (expected none)", k, tostring(got)))
        end
    end
    -- 4) 车况容差
    local lc = type(live.condition) == "table" and live.condition or {}
    local ec = exp.condition
    Slots.last_soft = nil
    for _, k in ipairs({ "body_health", "engine_health", "petrol_tank_health", "dirt", "interior_dirt", "mud" }) do
        local g = lc[k]
        if not is_finite(g) or math.abs(g - ec[k]) > tol.health_eps then
            if k == "engine_health" then
                -- V2.4 real observation (emerus): SET_VEHICLE_ENGINE_HEALTH accepts the saved
                -- value but the game immediately reports another value after spawn (want 0.951,
                -- got 1.0 then 0.755); it is not a reliably restorable field. Keep the recorded
                -- value (never overwrite with a default) but do not fail the whole car on it.
                Slots.last_soft = Slots.last_soft or {}
                Slots.last_soft[#Slots.last_soft + 1] = string.format("condition.engine_health got=%s want=%s", tostring(g), tostring(ec[k]))
            else
                bad(string.format("condition.%s got=%s want=%s", k, tostring(g), tostring(ec[k])))
            end
        end
    end
    if lc.tyres_can_burst ~= ec.tyres_can_burst then bad("condition.tyres_can_burst") end
    if lc.has_roof ~= nil and ec.has_roof ~= nil and lc.has_roof ~= ec.has_roof then bad("condition.has_roof") end
    if lc.roof_state ~= nil and lc.roof_state ~= ec.roof_state then bad("condition.roof_state") end
    local lb, eb = {}, {}
    for _, i in ipairs(type(lc.tyres_burst) == "table" and lc.tyres_burst or {}) do lb[#lb + 1] = tostring(i) end
    for _, i in ipairs(ec.tyres_burst) do eb[#eb + 1] = tostring(i) end
    table.sort(lb); table.sort(eb)
    if table.concat(lb) ~= table.concat(eb) then bad("condition.tyres_burst got=[" .. table.concat(lb) .. "] want=[" .. table.concat(eb) .. "]") end
    -- 5) 灯态：只比非 volatile 的 on（apply_post 只恢复 on==true 的非 volatile 组）
    local lgroups = type(live.lights) == "table" and live.lights.groups or nil
    if type(lgroups) ~= "table" then
        bad("lights unreadable")
    else
        local by, want_on = {}, {}
        for _, g in ipairs(lgroups) do if type(g) == "table" and type(g.name) == "string" then by[g.name] = g end end
        for _, g in ipairs(exp.lights.groups) do want_on[g.name] = g.on == true end
        for _, sg in ipairs(LIGHT_GROUPS) do
            if sg.volatile ~= true then
                local g = by[sg.name]
                local want = want_on[sg.name] == true
                local autoHead = (opts.seated and (sg.name=="fullbeam" or sg.name=="headlights")) or sg.name=="headlights" and rec.fit and rec.fit.src=="park" and rec.cond.er==false
                if type(g) ~= "table" or (not autoHead and (g.on == true) ~= want) then
                    bad(string.format("lights.%s got=%s want=%s", sg.name, tostring(g and g.on), tostring(want)))
                end
            end
        end
    end
    -- 6) 车牌类型
    if type(live.plate) == "table" and live.plate.type ~= exp.plate.type then
        bad(string.format("plate.type got=%s want=%s", tostring(live.plate.type), tostring(exp.plate.type)))
    end
    -- 7) 位姿 / 血量 / 贴地
    if type(pos) == "table" then
        local slot = opts.slot
        local rest = exp.fit and exp.fit.rest
        if slot then
            if not is_finite(pos.x) or math.abs(pos.x - slot.x) > tol.xy then bad(string.format("pos.x got=%s want=%.3f", tostring(pos.x), slot.x)) end
            if not is_finite(pos.y) or math.abs(pos.y - slot.y) > tol.xy then bad(string.format("pos.y got=%s want=%.3f", tostring(pos.y), slot.y)) end
            if is_finite(pos.heading) then
                local target = slot.hd
                local diff = math.atan2(math.sin(pos.heading - target), math.cos(pos.heading - target))
                if math.abs(diff) > math.acos(math.max(-1, math.min(1, tol.heading_cos))) then
                    bad(string.format("heading got=%.3f want=%.3f", pos.heading, target))
                end
            else
                bad("heading unreadable")
            end
        end
        if rest then
            local wantz = Slots.FLOOR_Z + rest
            if not is_finite(pos.z) or math.abs(pos.z - wantz) > tol.z then
                bad(string.format("pos.z got=%s want=%.3f (rest=%.3f)", tostring(pos.z), wantz, rest))
            end
            if is_finite(pos.minz) and is_finite(pos.z) then
                local low = (pos.z - Slots.FLOOR_Z) + pos.minz
                if low < tol.low_min or low > tol.low_max then
                    bad(string.format("fit.low=%.3f outside [%.2f, %.2f]", low, tol.low_min, tol.low_max))
                end
            end
        end
        local bh = pos.body_health
        if bh == nil and is_finite(lc.body_health) then bh = lc.body_health end
        if opts.skip_health ~= true and (not is_finite(bh) or math.abs(bh - ec.body_health) > tol.health_eps) then
            bad(string.format("body_health=%s expected %.3f", tostring(bh), ec.body_health))
        end
    end
    return #errs == 0, errs, { soft = wait }
end

-- ============================================================================
-- 6. 车高 / 悬浮策略（不推广固定车高）
--    minz = MISC::GET_MODEL_DIMENSIONS(model_hash).min.z（reference/film/rest3.luau 已对 30 款车用过）
--    实测 low = (target_z - floor) + minz ∈ [-0.162, +0.014]（heights.txt）；模型 bbox 底略低于地板。
--    fit_plan(rec, minz) -> { mode="trust"|"settle"|"reject", rest, drop, low, reason }
-- ============================================================================
function Slots.fit_plan(rec, minz)
    local tol = Slots.TOL
    local rest = rec.fit and rec.fit.rest or nil
    local has_rest = is_finite(rest) and rest >= tol.rest_min and rest <= tol.rest_max
    local has_minz = is_finite(minz) and minz < 0 and minz > -3
    if has_rest and has_minz then
        local low = rest + minz
        if low >= tol.low_min and low <= tol.low_max then
            return { mode = "trust", rest = rest, low = low, drop = 0 }
        elseif low > tol.low_max and low <= tol.settle_low_max then
            local drop = low - (-0.03)       -- 目标：落到 bbox 底大致低于地板 3cm（30 车实测中位）
            if drop <= tol.drop_max then
                return { mode = "settle", rest = rest, low = low, drop = drop }
            end
            return { mode = "reject", rest = rest, low = low, reason = "drop_too_large" }
        elseif low < tol.low_min then
            return { mode = "reject", rest = rest, low = low, reason = "sunk_low=" .. string.format("%.3f", low) }
        else
            return { mode = "reject", rest = rest, low = low, reason = "floating_low=" .. string.format("%.3f", low) }
        end
    elseif has_minz and not has_rest then
        local guess = -minz + 0.02
        if guess > 1.60 then return { mode = "reject", reason = "no_fit_and_model_too_tall" } end
        return { mode = "settle", rest = guess, low = 0.02, drop = 0.21 }
    elseif has_rest and not has_minz then
        -- 读不到模型尺寸：退回记录里的 rest（与单车一致），但无法做 low 带核验 → 标 unchecked
        return { mode = "trust", rest = rest, unchecked = true, drop = 0 }
    end
    return { mode = "reject", reason = "no_fit_no_dimensions" }
end

-- settle 后复核：z=落定后的世界 z；body=撞后车身血量；minz 可缺省
function Slots.fit_after_settle(z, body_health, minz, expected)
    if not is_finite(z) then return nil, "invalid_z" end
    local tol = Slots.TOL
    local rest = round(z - Slots.FLOOR_Z, 3)
    if rest < tol.rest_min or rest > tol.rest_max then return nil, "rest_out_of_range " .. tostring(rest) end
    if not is_finite(body_health) or math.abs(body_health - (expected or 1)) > tol.health_eps then
        return nil, "body_health_after_settle=" .. tostring(body_health)
    end
    if is_finite(minz) then
        local low = (z - Slots.FLOOR_Z) + minz
        if low < -0.24 or low > 0.06 then return nil, string.format("low_after_settle=%.3f", low) end
    end
    return rest
end

-- ============================================================================
-- 7. 存储事务：meta / hold / park / take / move / recover
-- ============================================================================
local function now_or(opts) return (opts and opts.now) or Slots.now() end

function Slots.same_record(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    if a.v ~= b.v or a.st ~= b.st or a.rid ~= b.rid then return false end
    if a.st == "hold" then return a.t == b.t and a.op == b.op end
    return a.chk == b.chk and a.t == b.t and Slots.validate_record(a) and Slots.validate_record(b) and canonical(a)==canonical(b)
end

local function new_meta()
    local m = { v = 2, schema = Slots.SCHEMA, site = Slots.SITE, cap = Slots.CAPACITY, floor = Slots.FLOOR_Z,
                gen = 1, inst = Slots.new_rid("inst"), t = Slots.now() }
    m.chk = fnv1a32(canonical_meta(m))
    return m
end

local function valid_meta(m)
    return type(m) == "table" and m.v == 2 and m.schema == Slots.SCHEMA and m.site == Slots.SITE
        and m.cap == Slots.CAPACITY and m.floor == Slots.FLOOR_Z and is_finite(m.t)
        and m.chk == fnv1a32(canonical_meta(m))
end

local function valid_tx(x)
    return type(x) == "table" and x.v == 2 and (x.op == "move" or x.op == "take")
        and type(x.from) == "string" and BY_ID[x.from] ~= nil and type(x.rid) == "string" and is_finite(x.t)
        and x.chk == fnv1a32(canonical_tx(x))
        and (x.op == "take" or (type(x.to) == "string" and BY_ID[x.to] ~= nil))
end

-- hold 记录本身没有 chk（极小、瞬态；重启即丢弃）
local function valid_hold(r)
    return type(r) == "table" and r.v == 2 and r.st == "hold" and type(r.rid) == "string" and #r.rid <= 64
        and is_finite(r.t) and r.op == "park"
end

Slots.valid_hold = valid_hold
Slots.valid_meta = valid_meta
Slots.valid_tx = valid_tx

-- boot(opts) -> ctx
--   ctx.mode = "ready" | "fresh" | "unreadable" | "incompatible" | "error"
--   只有 ready / fresh 可写；其它模式一律不写（保留现场）。
function Slots.boot(opts)
    opts = opts or {}
    local S = Slots.store
    local ctx = {
        mode = "error", writable = false, issues = {}, records = {}, holds = {}, stale_holds = {},
        quarantine = {}, meta = nil, tx = nil, tx_blocked = false, occupied = 0, migrated = nil, scanned = 0,
    }
    local function issue(code, detail) ctx.issues[#ctx.issues + 1] = { code = code, detail = detail } end
    ctx._issue = issue
    local keys = S.keys()
    if type(keys) ~= "table" then
        issue("keys_unavailable", "vise.storage.keys() failed")
        return ctx
    end
    local meta = S.get(Slots.META_KEY)
    if meta == nil then
        -- 可能有旧 key（lab20_snapshot）或游离槽位 key；先探测可写性，区分“新库”和“只读/损坏库”
        local ok, err = S.set(Slots.PROBE_KEY, { v = 2, t = now_or(opts) })
        if not ok then
            ctx.mode = "unreadable"
            issue("storage_not_writable", tostring(err))
            return ctx
        end
        S.remove(Slots.PROBE_KEY)
        local stray = 0
        for _, k in ipairs(keys) do
            if Slots.is_slot_key(k) or k == Slots.TX_KEY then stray = stray + 1 end
        end
        if stray > 0 then
            ctx.mode = "incompatible"
            issue("slot_keys_without_meta", tostring(stray) .. " slot/tx keys exist but g30:meta is missing; refusing to overwrite")
            return ctx
        end
        ctx.legacy = S.get(Slots.LEGACY_KEY)
        ctx.mode = "fresh"
        ctx.writable = true
        return ctx
    end
    if not valid_meta(meta) then
        ctx.mode = "incompatible"
        issue("meta_invalid", "g30:meta exists but is not a valid gallery30.slots.v2 meta; keep file untouched")
        return ctx
    end
    ctx.meta = meta
    ctx.mode = "ready"
    ctx.writable = true
    ctx.legacy = S.get(Slots.LEGACY_KEY)   -- ready 模式也读旧 key：R02 空且 parked==true 时允许迁移（只迁一次）

    -- 扫描槽位 key
    for _, k in ipairs(keys) do
        if Slots.is_slot_key(k) then
            local id = Slots.key_slot(k)
            if BY_ID[id] == nil then
                issue("unknown_slot_key", tostring(k))
            else
                ctx.scanned = ctx.scanned + 1
                local raw = S.get(k)
                if raw == nil then
                    issue("read_nil", id)
                elseif type(raw) == "table" and raw.st == "hold" then
                    if valid_hold(raw) then
                        ctx.stale_holds[#ctx.stale_holds + 1] = id
                        ctx.holds[id] = raw
                    else
                        ctx.quarantine[id] = { raw = raw, err = "invalid hold" }
                        issue("invalid_hold", id)
                    end
                else
                      local ok, err = Slots.validate_record(raw, { skip_chk = opts.defer == true })
                    if ok and raw.st == "parked" then
                        ctx.records[id] = raw
                    else
                        ctx.quarantine[id] = { raw = raw, err = err or "not parked" }
                        issue("invalid_record", id .. ": " .. tostring(err))
                    end
                end
            end
        end
    end

    if opts.defer then
        ctx.writable = false
        ctx.pending = true
        return ctx
    end
    return Slots.finish_boot(ctx, opts)
end

function Slots.finish_boot(ctx, opts)
    local S, issue = Slots.store, ctx._issue
    local seen,tx = {},S.get(Slots.TX_KEY)
    for id,rec in pairs(ctx.records) do
        local ok,why = Slots.validate_record(rec)
        local other=seen[rec.rid]
        local moving=other and valid_tx(tx) and tx.op=="move" and tx.rid==rec.rid
            and ((tx.from==id and tx.to==other) or (tx.to==id and tx.from==other))
            and Slots.same_record(rec,ctx.records[other])
        if not ok or (other and not moving) then
            issue("bad_or_duplicate",id .. ":" .. tostring(why or rec.rid))
            ctx.writable,ctx.mode = false,"blocked"
            return ctx
        end
        seen[rec.rid] = id
    end
    ctx.pending,ctx.writable = false,true
    -- 旧占位：占位阶段没有写入任何车辆数据，崩溃/重启后直接丢弃；清不掉就保留成阻塞项
    for _, id in ipairs(ctx.stale_holds) do
        local ok = S.remove(Slots.slot_key(id))
        if ok and S.get(Slots.slot_key(id)) == nil then
            ctx.holds[id] = nil
        else
            issue("stale_hold_clear_failed", id)
        end
    end

    -- 事务恢复
    Slots.recover_tx(ctx, opts)

    local n = 0
    for _ in pairs(ctx.records) do n = n + 1 end
    ctx.occupied = n
    return ctx
end

-- init_store(ctx) -> ok, err：fresh 库写 meta（先 meta 后槽位；meta 失败则整体不写）
function Slots.init_store(ctx, opts)
    if ctx.mode ~= "fresh" then return false, "not fresh (" .. tostring(ctx.mode) .. ")" end
    local S = Slots.store
    local meta = new_meta()
    local ok, err = S.set(Slots.META_KEY, meta)
    if not ok then ctx.mode = "unwritable"; ctx.writable = false; return false, "meta_write:" .. tostring(err) end
    local rb = S.get(Slots.META_KEY)
    if not valid_meta(rb) or rb.inst ~= meta.inst then
        -- 回滚：尽量恢复成“无 meta”的状态，避免半初始化
        S.remove(Slots.META_KEY)
        ctx.mode = "unwritable"; ctx.writable = false
        return false, "meta_readback_mismatch"
    end
    ctx.meta = rb
    ctx.mode = "ready"
    ctx.writable = true
    return true
end

-- migrate_legacy(ctx, opts) -> ok, rec|err
--   旧 single20 的 lab20_snapshot -> 槽位记录（默认 R02）。只在 parked==true 时迁移；不删旧 key。
--   opts: slot ("R02"), rest (0.272), now, rid, src ("legacy")
function Slots.migrate_legacy(ctx, opts)
    opts = opts or {}
    if not ctx.writable then return false, "not_writable" end
    local S = Slots.store
    local legacy = ctx.legacy or S.get(Slots.LEGACY_KEY)
    if type(legacy) ~= "table" then return false, "no_legacy" end
    if legacy.parked ~= true then return false, "legacy_not_parked (car was in aisle; use flow to deliver it)" end
    if type(legacy.mods) ~= "table" or legacy.mods.ok ~= true or type(legacy.mods.installed) ~= "table" or #legacy.mods.installed == 0 then
        return false, "legacy snapshot incomplete (mods.ok/installed)"
    end
    local slot_id = opts.slot or "R02"
    local def = BY_ID[slot_id]
    if not def then return false, "bad slot" end
    local key = Slots.slot_key(slot_id)
    if ctx.records[slot_id] ~= nil or S.get(key) ~= nil then return false, "slot_busy:" .. slot_id end
    local rec, err = Slots.record_from_capture(legacy, {
        slot = slot_id, rid = opts.rid, rest = opts.rest ~= nil and opts.rest or 0.272,
        src = opts.src or "legacy", now = opts.now or now_or(opts),
    })
    if not rec then return false, err end
    local ok, cerr = Slots.commit_park(ctx, slot_id, rec, { now = opts.now })
    if not ok then return false, cerr end
    ctx.migrated = slot_id
    return true, rec
end

-- commit_park(ctx, slot_id, rec, opts) -> ok, err
--   单 key 原子 set 即提交；随后 readback 校验，不一致则把旧值写回（回滚）。
--   冲突规则：槽位已有 parked 记录 -> slot_occupied（除非 opts.replace_rid == 旧 rid）；
--             槽位是 hold -> 只允许同 rid 的调用者覆盖（opts.rid）。
function Slots.commit_park(ctx, slot_id, rec, opts)
    opts = opts or {}
    if not ctx.writable then return false, "not_writable" end
    local def = BY_ID[slot_id]
    if not def then return false, "bad_slot" end
    local okv, verr = Slots.validate_record(rec)
    if not okv or rec.st ~= "parked" then return false, "invalid_record:" .. tostring(verr) end
    local S = Slots.store
    local key = Slots.slot_key(slot_id)
    for id,other in pairs(ctx.records) do
        if id ~= slot_id and other.rid == rec.rid then return false,"duplicate_rid" end
    end
    local prev = S.get(key)
    if prev ~= nil then
        if type(prev) == "table" and prev.st == "parked" then
            if not (opts.replace_rid and prev.rid == opts.replace_rid) then return false, "slot_occupied" end
        elseif type(prev) == "table" and prev.st == "hold" then
            if not (opts.rid and prev.rid == opts.rid) then return false, "slot_held_by_other" end
        else
            return false, "slot_quarantined"
        end
    end
    local ok, err = S.set(key, rec)
    if not ok then return false, "write:" .. tostring(err) end
    local rb = S.get(key)
    if not Slots.same_record(rb, rec) then
        local rb_ok
        if prev == nil then rb_ok = S.remove(key) else rb_ok = S.set(key, prev) end
        return false, "readback_mismatch;rollback=" .. tostring(rb_ok)
    end
    local prev_parked = type(prev) == "table" and prev.st == "parked"
    ctx.records[slot_id] = copy(rec)
    ctx.holds[slot_id] = nil
    if not prev_parked then ctx.occupied = ctx.occupied + 1 end
    return true
end

-- write_hold(ctx, slot_id, rid) -> ok, err
--   占位：只有 {v,st="hold",rid,t,op} 六个字段；槽位已有任何记录都拒绝（先 release/boot 清）。
function Slots.write_hold(ctx, slot_id, rid, opts)
    if not ctx.writable then return false, "not_writable" end
    if BY_ID[slot_id] == nil then return false, "bad_slot" end
    if ctx.tx_blocked then return false, "tx_blocked" end
    local S = Slots.store
    local key = Slots.slot_key(slot_id)
    local prev = S.get(key)
    if prev ~= nil then
        if type(prev) == "table" and prev.st == "hold" and prev.rid == rid then return true end
        return false, "slot_busy"
    end
    local hold = { v = 2, st = "hold", rid = rid, t = now_or(opts), op = "park" }
    local ok, err = S.set(key, hold)
    if not ok then return false, "write:" .. tostring(err) end
    local rb = S.get(key)
    if not Slots.same_record(rb, hold) then
        S.remove(key)
        return false, "hold_readback_mismatch"
    end
    ctx.holds[slot_id] = hold
    return true
end

-- release_hold(ctx, slot_id, rid?) -> ok；只清自己（或 rid 省略时清任意 hold），不碰 parked 记录
function Slots.release_hold(ctx, slot_id, rid)
    if not ctx.writable then return false, "not_writable" end
    local S = Slots.store
    local key = Slots.slot_key(slot_id)
    local cur = S.get(key)
    if cur == nil then ctx.holds[slot_id] = nil; return true end
    if type(cur) ~= "table" or cur.st ~= "hold" then return false, "not_a_hold" end
    if rid ~= nil and cur.rid ~= rid then return false, "hold_owner_mismatch" end
    local ok = S.remove(key)
    if not ok or S.get(key) ~= nil then return false, "hold_clear_failed" end
    ctx.holds[slot_id] = nil
    return true
end

-- begin_take(ctx, slot_id, rid, opts) -> ok, err
--   写 g30:tx {op="take", from, rid}；槽位记录保持 parked（取车成功前不清记录）。
function Slots.begin_take(ctx, slot_id, rid, opts)
    if not ctx.writable then return false, "not_writable" end
    if ctx.tx_blocked then return false, "tx_blocked" end
    if BY_ID[slot_id] == nil then return false, "bad_slot" end
    local S = Slots.store
    local rec = ctx.records[slot_id]
    if rec == nil then
        local raw = S.get(Slots.slot_key(slot_id))
        if type(raw) ~= "table" or raw.st ~= "parked" then return false, "slot_empty" end
        rec = raw
    end
    if rid == nil then rid = rec.rid end
    if rec.rid ~= rid then return false, "rid_mismatch" end
    if S.get(Slots.TX_KEY) ~= nil then return false, "tx_busy" end
    local tx = { v = 2, op = "take", from = slot_id, rid = rid, t = now_or(opts) }
    tx.chk = fnv1a32(canonical_tx(tx))
    local ok, err = S.set(Slots.TX_KEY, tx)
    if not ok then return false, "tx_write:" .. tostring(err) end
    local rb = S.get(Slots.TX_KEY)
    if not valid_tx(rb) or rb.op ~= "take" or rb.from ~= slot_id or rb.rid ~= rid then
        S.remove(Slots.TX_KEY)
        return false, "tx_readback_mismatch"
    end
    ctx.tx = rb
    return true, tx
end

-- commit_take(ctx, slot_id, rid, opts) -> ok, err
--   取车成功后的“清槽”：set(key,nil)/remove -> readback nil -> 清 tx。remove 失败则记录仍在（不吞车）。
function Slots.commit_take(ctx, slot_id, rid, opts)
    opts = opts or {}
    if not ctx.writable then return false, "not_writable" end
    local S = Slots.store
    local key = Slots.slot_key(slot_id)
    local cur = S.get(key)
    if cur == nil then
        -- 槽位已经空了：清掉匹配的 tx 即可
        local tx = S.get(Slots.TX_KEY)
        if type(tx) == "table" and tx.op == "take" and tx.from == slot_id and (rid == nil or tx.rid == rid) then S.remove(Slots.TX_KEY) end
        ctx.records[slot_id] = nil
        ctx.tx = nil
        return true, "already_empty"
    end
    if type(cur) ~= "table" or cur.st ~= "parked" then return false, "not_parked:" .. tostring(type(cur) == "table" and cur.st or type(cur)) end
    if rid ~= nil and cur.rid ~= rid then return false, "rid_mismatch" end
    local tx = S.get(Slots.TX_KEY)
    if not opts.force and not (type(tx) == "table" and tx.op == "take" and tx.from == slot_id and (rid == nil or tx.rid == cur.rid)) then
        return false, "no_matching_take_tx"
    end
    local ok, err = S.remove(key)
    if not ok then return false, "clear_failed:" .. tostring(err) end
    if S.get(key) ~= nil then
        -- 删失败/没生效：不做任何其它改动，记录仍是 parked，tx 留着让 recover 处理
        return false, "clear_readback_failed"
    end
    S.remove(Slots.TX_KEY)
    ctx.records[slot_id] = nil
    ctx.tx = nil
    if ctx.occupied > 0 then ctx.occupied = ctx.occupied - 1 end
    return true
end

-- abort_take(ctx) -> ok：取车未成功（超时/玩家离开/失败），清 tx，记录保持 parked
function Slots.abort_take(ctx)
    if not ctx.writable then return false, "not_writable" end
    local S = Slots.store
    local tx = S.get(Slots.TX_KEY)
    if tx ~= nil then
        if type(tx) == "table" and tx.op == "take" then S.remove(Slots.TX_KEY) else return false, "not_a_take_tx" end
    end
    ctx.tx = nil
    return true
end

-- recover_tx(ctx, opts) -> action:string
--   启动时（boot）或在 move 失败后调用。规则：
--     take : 槽位记录还在 -> 保持 parked（取车没提交，宁可车还在馆里）；记录没了 -> 取车已完成；清 tx
--     move : 按 rid 找 from/to 两份记录；to 有则保留 to、清 from；to 无而 from 有 -> 重写 to、清 from；都没有 -> 清 tx（丢日志）
--     无法识别/校验和错 -> 保留 tx、ctx.tx_blocked=true，不做任何写（保留现场）
function Slots.recover_tx(ctx, opts)
    opts = opts or {}
    local S = Slots.store
    local tx = S.get(Slots.TX_KEY)
    ctx.tx = nil
    if tx == nil then return "none" end
    if not valid_tx(tx) then
        ctx.tx_blocked = true
        ctx._issue("tx_invalid", "g30:tx exists but invalid; keep file, no slot writes")
        return "tx_invalid"
    end
    ctx.tx = tx
    local action
    if tx.op == "take" then
        local cur = S.get(Slots.slot_key(tx.from))
        if type(cur) == "table" and cur.st == "parked" then
            -- 记录还在：取车没走到清槽；保留记录（若 rid 不一致则只清 tx）
            action = (cur.rid == tx.rid) and "take_rolled_back_to_parked" or "take_rid_mismatch_kept_record"
        else
            action = "take_already_committed"
            if ctx.records[tx.from] ~= nil then ctx.records[tx.from] = nil; ctx.occupied = math.max(0, ctx.occupied - 1) end
        end
        S.remove(Slots.TX_KEY)
        ctx.tx = nil
        return action
    end
    -- move
    local from_key, to_key = Slots.slot_key(tx.from), Slots.slot_key(tx.to)
    local fr, tr = S.get(from_key), S.get(to_key)
    local from_ok = type(fr) == "table" and fr.st == "parked" and fr.rid == tx.rid and Slots.validate_record(fr)
    local to_ok = type(tr) == "table" and tr.st == "parked" and tr.rid == tx.rid and Slots.validate_record(tr)
    if to_ok and from_ok then
        -- 两份都在：保留 to（新位置），清 from
        local ok = S.remove(from_key)
        action = (ok and S.get(from_key) == nil) and "move_kept_to_cleared_from" or "move_duplicate_left;tx_kept"
        if action:find("tx_kept") then ctx.tx_blocked = true; return action end
        ctx.records[tx.from] = nil; ctx.records[tx.to] = tr
    elseif to_ok and not from_ok then
        -- 已写到 to；from 已清（或本来就没有）
        action = "move_completed"
        if fr ~= nil then S.remove(from_key) end
        ctx.records[tx.from] = nil; ctx.records[tx.to] = tr
    elseif from_ok and not to_ok then
        -- 还没写到 to（或 to 被占）：重写 to
        local occupied_other = tr ~= nil
        if occupied_other then ctx.tx_blocked = true; return "move_target_busy;tx_kept" end
        local ok, err = S.set(to_key, fr)
        local rb = S.get(to_key)
        if ok and Slots.same_record(rb, fr) then
            local ok2 = S.remove(from_key)
            if ok2 and S.get(from_key) == nil then
                action = "move_replayed_to_then_cleared_from"
                ctx.records[tx.from] = nil; ctx.records[tx.to] = fr
            else
                ctx.tx_blocked = true
                return "move_replay_clear_from_failed;tx_kept"
            end
        else
            ctx.tx_blocked = true
            return "move_replay_write_failed:" .. tostring(err) .. ";tx_kept"
        end
    else
        action = "move_neither_found_dropped"
    end
    S.remove(Slots.TX_KEY)
    ctx.tx = nil
    return action
end

-- move(ctx, from, to, opts) -> ok, err
--   跨槽位移动：tx 日志 -> 写 to -> 读回 -> 清 from -> 读回 -> 清 tx。任一步失败调 recover_tx 收尾。
function Slots.move(ctx, from, to, opts)
    opts = opts or {}
    if not ctx.writable then return false, "not_writable" end
    if ctx.tx_blocked then return false, "tx_blocked" end
    if from == to then return false, "same_slot" end
    local S = Slots.store
    local from_key, to_key = Slots.slot_key(from), Slots.slot_key(to)
    if not BY_ID[from] or not BY_ID[to] then return false, "bad_slot" end
    local fr = S.get(from_key)
    if type(fr) ~= "table" or fr.st ~= "parked" then return false, "from_not_parked" end
    local okv, verr = Slots.validate_record(fr)
    if not okv then return false, "from_invalid:" .. tostring(verr) end
    if S.get(to_key) ~= nil then return false, "target_occupied" end
    if S.get(Slots.TX_KEY) ~= nil then return false, "tx_busy" end
    local tx = { v = 2, op = "move", from = from, to = to, rid = fr.rid, t = now_or(opts) }
    tx.chk = fnv1a32(canonical_tx(tx))
    local ok, err = S.set(Slots.TX_KEY, tx)
    if not ok then return false, "tx_write:" .. tostring(err) end
    local rb = S.get(Slots.TX_KEY)
    if not valid_tx(rb) or rb.op ~= "move" or rb.from ~= from or rb.to ~= to or rb.rid ~= fr.rid then
        S.remove(Slots.TX_KEY)
        return false, "tx_readback_mismatch"
    end
    ctx.tx = rb
    local okw, werr = S.set(to_key, fr)
    local rbw = S.get(to_key)
    if not okw or not Slots.same_record(rbw, fr) then
        if rbw ~= nil and not Slots.same_record(rbw, fr) then S.remove(to_key) end
        local act = Slots.recover_tx(ctx)
        return false, "write_to_failed:" .. tostring(werr) .. ";recover=" .. tostring(act)
    end
    local okr = S.remove(from_key)
    if not okr or S.get(from_key) ~= nil then
        local act = Slots.recover_tx(ctx)
        return false, "clear_from_failed;recover=" .. tostring(act)
    end
    S.remove(Slots.TX_KEY)
    ctx.tx = nil
    ctx.records[from] = nil
    ctx.records[to] = copy(fr)
    return true
end

-- 保存自动校准后的 rest（只改 fit；走整条记录替换 + readback；冲突/失败时保留旧记录并返回 false）
function Slots.update_fit(ctx, slot_id, rid, rest, src, opts)
    if not ctx.writable then return false, "not_writable" end
    if BY_ID[slot_id] == nil then return false, "bad_slot" end
    if not is_finite(rest) or rest < Slots.TOL.rest_min or rest > Slots.TOL.rest_max then return false, "bad_rest" end
    local S = Slots.store
    local key = Slots.slot_key(slot_id)
    local cur = S.get(key)
    if type(cur) ~= "table" or cur.st ~= "parked" then return false, "not_parked" end
    if rid ~= nil and cur.rid ~= rid then return false, "rid_mismatch" end
    if not Slots.same_record(cur,ctx.records[slot_id]) then return false,"changed_on_disk" end
    local rec = copy(cur)
    rec.fit = { rest = round(rest, 3), src = src or "auto" }
    rec.t = now_or(opts)
    rec.chk = fnv1a32(canonical(rec))
    local ok, err = Slots.commit_park(ctx, slot_id, rec, { rid = cur.rid, replace_rid = cur.rid, now = opts and opts.now })
    if not ok then return false, err end
    return true, rec
end

-- ============================================================================
-- 8. 加载计划 / 进度汇总（纯函数；natives 由 controller 调）
-- ============================================================================
-- plan_view(ctx) -> { occupied=n, ids={...}, skipped={...} }
--   只返回有效 parked 记录（只生成占用位）；quarantine/hold 不算占用、也不 spawn，但会出现在 skipped 供日志/门。
function Slots.plan_view(ctx)
    local ids, occupied = {}, 0
    for _, id in ipairs(ORDER) do
        if ctx.records[id] ~= nil then ids[#ids + 1] = id; occupied = occupied + 1 end
    end
    local skipped = {}
    for id, q in pairs(ctx.quarantine or {}) do skipped[#skipped + 1] = { id = id, reason = "quarantine:" .. tostring(q.err) } end
    for id in pairs(ctx.holds or {}) do skipped[#skipped + 1] = { id = id, reason = "hold" } end
    for _, it in ipairs(ctx.issues or {}) do
        if it.code == "stale_hold_clear_failed" then skipped[#skipped + 1] = { id = it.detail, reason = "hold_clear_failed" } end
    end
    table.sort(skipped, function(a, b) return tostring(a.id) < tostring(b.id) end)
    return { occupied = occupied, ids = ids, skipped = skipped }
end

-- gate_table(show) -> 给 studio 的只读表（字段保持原始类型，<= 1024 nodes；建议 controller 自己构造，勿直接返回内部表）
--   show = { phase="idle"|"loading"|"settled", inside=bool, occupied=0, ready=0, failed=0, blocked=0, elapsed=0, started=None, settled=None }
function Slots.gate_table(show)
    show = show or {}
    local occupied = show.occupied or 0
    local ready = show.ready or 0
    local failed = show.failed or 0
    local blocked = show.blocked or 0
    return {
        v = 1,
        phase = show.phase or "idle",
        inside = show.inside == true,
        occupied = occupied, ready = ready, failed = failed, blocked = blocked,
        pending = math.max(0, occupied - ready - failed),
        all_ok = (show.phase == "settled" and show.inside == true and not show.error and failed == 0 and blocked == 0 and ready == occupied),
        elapsed = round(show.elapsed or 0, 2),
    }
end

-- ============================================================================
-- 9. 自测（纯函数；用内存 mock 存储，不依赖 vise；见 tools/selftest_harness.luau）
-- ============================================================================
local function make_mock()
    local data, seq = {}, 0
    local M = { data = data, fail_set = nil, fail_remove = nil, frozen = false, max_nodes = 1024, max_bytes = 65536, max_keys = 256, sets = 0,
                tamper_key = nil, on_set = nil }
    local function enc(v)
        local t = type(v)
        if t == "nil" then return "null" end
        if t == "boolean" then return v and "true" or "false" end
        if t == "number" then return tostring(v) end
        if t == "string" then return '"' .. v .. '"' end
        if t == "table" then
            local n = #v
            local is_arr = n > 0
            if is_arr then
                local parts = {}
                for i = 1, n do parts[i] = enc(v[i]) end
                return "[" .. table.concat(parts, ",") .. "]"
            end
            local ks = {}
            for k in pairs(v) do ks[#ks + 1] = k end
            table.sort(ks)
            local parts = {}
            for i, k in ipairs(ks) do parts[i] = '"' .. tostring(k) .. '":' .. enc(v[k]) end
            return "{" .. table.concat(parts, ",") .. "}"
        end
        return "null"
    end
    M._enc = enc
    function M.keys()
        local out = {}
        for k in pairs(data) do out[#out + 1] = k end
        table.sort(out)
        return out
    end
    function M.get(k)
        if M.tamper_key == k and data[k] ~= nil then
            M.tamper_key = nil
            local z = copy(data[k]); z.rid = "tampered"; z.chk = 0
            return z
        end
        return data[k] ~= nil and copy(data[k]) or nil
    end
    function M.set(k, v)
        if M.frozen then return false, "write_failed" end
        if M.fail_set == k then return false, "write_failed" end
        if count_nodes(v) > M.max_nodes then return false, "limit:value exceeds node limit" end
        if M.data[k] == nil and #M.keys() >= M.max_keys then return false, "write_failed" end
        local cand = copy(data); cand[k] = copy(v)
        if #enc(cand) > M.max_bytes then return false, "write_failed" end
        data[k] = copy(v); seq = seq + 1; M.sets = M.sets + 1
        if M.on_set then M.on_set(k, v) end
        return true
    end
    function M.remove(k)
        if M.frozen then return false, "remove_failed" end
        if M.fail_remove == k then return false, "remove_failed" end
        if data[k] == nil then return false, "remove_failed" end
        data[k] = nil
        return true
    end
    return M
end
Slots.make_mock = make_mock

local function sample_snapshot()
    local groups = {}
    for i, g in ipairs(LIGHT_GROUPS) do
        groups[i] = { hash = g.hash, name = g.name, on = (i == 1 or i == 5), flag = (i == 2), volatile = g.volatile == true }
    end
    return {
        schema = "posegarage.vehicle_snapshot.v1",
    model = { hash = "0x9132B1FA6B156C7C", name = "emerus" }, -- vise-validate: model-hash
        mods = { ok = true, installed = { 874559274, 2016870472, 2495628390, 3695887359, 4229586130, 3969143582 } },
        paint = {
            primary = { item = 3528595105, r = 180, g = 180, b = 180, rgb = { 180, 180, 180 } },
            secondary = { item = 2072682893, r = 180, g = 180, b = 180, rgb = { 180, 180, 180 } },
            pearlescent = { item = 1049353677, r = 74, g = 58, b = 53, rgb = { 74, 58, 53 } },
            tertiary = { item = 3824323057, r = 180, g = 180, b = 180, rgb = { 180, 180, 180 } },
        },
        condition = { dirt = 0.5126, interior_dirt = 0, mud = 0, engine_health = 1, body_health = 1, petrol_tank_health = 1,
                      tyres_can_burst = true, engine_running = false, wheel_count = 4, has_roof = true, roof_state = 0, tyres_burst = { 2 } },
        lights = { groups = groups },
        plate = { type = 0 },
    }
end
Slots.sample_snapshot = sample_snapshot

-- _selftest() -> ok:boolean, fails:string[], notes:string[]
function Slots._selftest()
    local fails, notes = {}, {}
    local npass = 0
    local function check(cond, msg)
        if cond then npass = npass + 1 else fails[#fails + 1] = msg end
    end
    local function note(s) notes[#notes + 1] = s end

    -- T1 codec / checksum
    local snap = sample_snapshot()
    local rec, err = Slots.record_from_capture(snap, { slot = "R02", rid = "rid-A", rest = 0.272, src = "film", now = 1000 })
    check(rec ~= nil, "encode: " .. tostring(err))
    if rec then
        check(count_nodes(rec) <= 1024, "record nodes <= 1024")
        check(count_depth(rec) <= 8, "record depth <= 8")
        check(#rec.mods == 6 * 8, "mods hex length")
        check(rec.paint.p == 3528595105 and rec.paint.m == 1049353677, "paint items")
        check(rec.cond.bh == 1 and rec.cond.burst == "2", "cond")
        check(rec.lights.on == 2 ^ 0 + 2 ^ 4, "lights on mask " .. tostring(rec.lights.on))
        local exp = Slots.expand(rec, "R02")
        check(exp ~= nil and exp.mods.ok == true and #exp.mods.installed == 6, "expand mods")
        check(exp.condition.tyres_burst[1] == 2 and exp.lights.groups[1].on == true and exp.lights.groups[2].flag == true, "expand details")
        check(exp.paint.primary.item == 3528595105 and exp.paint.primary.r == 180 and exp.paint.pearlescent.hex == "#4A3A35", "expand paint")
        local okv = Slots.verify(rec, snap, nil, { slot = BY_ID["R02"] })
        check(okv, "verify(expanded, same capture) should pass")
        -- 篡改检测
        local bad = copy(rec); bad.mods = "deadbeef" .. bad.mods:sub(9)
        local okb = Slots.validate_record(bad)
        check(not okb, "tampered mods must fail chk")
        -- verify 抓到 mods 差异（重新算 chk 的合法记录 vs 活车少了 1 个 mod）
        local live_bad = copy(snap); live_bad.mods.installed = { 874559274 }
        local okv2, errs2 = Slots.verify(rec, live_bad, nil, { slot = BY_ID["R02"] })
        check(not okv2 and #errs2 > 0, "verify must catch mods mismatch")
        -- verify 抓到位姿/悬浮
        local okv3, _errs3 = Slots.verify(rec, snap, { x = 3257.4, y = -1589, z = 28.50, heading = math.pi / 2, body_health = 1, minz = -0.296 }, { slot = BY_ID["R02"] })
        check(not okv3, "verify must catch z mismatch")
        -- 注：z 错 0.228 时 pos.z 检查先报；单独测 low 带：z 正确但 minz 说明悬浮
        local okv4, errs4 = Slots.verify(rec, snap, { x = 3257.4, y = -1589, z = 28.272, heading = math.pi / 2, body_health = 1, minz = -0.10 }, { slot = BY_ID["R02"] })
        check(not okv4 and table.concat(errs4 or {}, " "):find("fit.low") ~= nil, "verify must catch floating low")
        -- 无 fit 记录可保存（未知车型且没有 fit 时；fit_plan 决定 settle/reject）
    local snap_nf = copy(snap); snap_nf.model.name = "mysterycar"; snap_nf.model.hash = "0x00000000DEADBEEF" -- vise-validate: model-hash
        local rec_nofit = Slots.record_from_capture(snap_nf, { rid = "rid-nf", now = 1000 })
        check(rec_nofit ~= nil and rec_nofit.fit == nil, "no-fit record allowed")
        -- 已知车型、快照里没有 fit 时：回退到 FILM_REST（只当 seed/迁移缺省，不当全局常量）
        local rec_film = Slots.record_from_capture(snap, { rid = "rid-film", now = 1000 })
        check(rec_film ~= nil and rec_film.fit ~= nil and rec_film.fit.rest == 0.272 and rec_film.fit.src == "film", "film rest fallback")
    end

    -- T2 fit_plan
    local function mk(fit)
        local r = copy(rec or {})
        r.fit = fit
        return r
    end
    local p1 = Slots.fit_plan(mk({ rest = 0.272, src = "film" }), -0.296)
    check(p1.mode == "trust", "fit trust: " .. tostring(p1.mode))
    local p2 = Slots.fit_plan(mk({ rest = 0.42, src = "film" }), -0.296)   -- low=+0.124 -> settle
    check(p2.mode == "settle" and p2.drop > 0 and p2.drop <= Slots.TOL.drop_max, "fit settle: " .. tostring(p2.mode))
    local p3 = Slots.fit_plan(mk({ rest = 0.90, src = "film" }), -0.296)   -- low=+0.604 -> reject
    check(p3.mode == "reject", "fit reject high: " .. tostring(p3.mode))
    local p4 = Slots.fit_plan(mk({ rest = 0.15, src = "film" }), -0.50)     -- low=-0.35 -> reject
    check(p4.mode == "reject", "fit reject sunk: " .. tostring(p4.mode))
    local p5 = Slots.fit_plan(mk(nil), -0.796)                             -- riata-like: no fit for unknown -> settle at -minz+0.02
    check(p5.mode == "settle" and p5.rest > 0.7 and p5.rest < 0.9, "fit no-fit settle: " .. tostring(p5.rest))
    local p6 = Slots.fit_plan(mk(nil), nil)
    check(p6.mode == "reject", "fit no-fit no-dims reject")
    local p7 = Slots.fit_plan(mk({ rest = 0.272, src = "film" }), nil)
    check(p7.mode == "trust" and p7.unchecked == true, "fit trust unchecked")
    check(Slots.fit_after_settle(28.60, 1.0, -0.63) == 0.6, "fit_after_settle ok")
    check(Slots.fit_after_settle(28.60, 0.5, -0.63) == nil, "fit_after_settle rejects low health")
    check(Slots.fit_after_settle(28.60, 1.0, -0.10) == nil, "fit_after_settle rejects floating low")

    -- T3 boot fresh + init + hold/commit + reload
    local M = make_mock(); Slots.use_store(M)
    local ctx = Slots.boot({ now = 1000 })
    check(ctx.mode == "fresh" and ctx.writable and ctx.occupied == 0, "fresh boot: " .. tostring(ctx.mode))
    local okm, em = Slots.init_store(ctx)
    check(okm and ctx.mode == "ready" and M.get(Slots.META_KEY) ~= nil, "init_store: " .. tostring(em))
    -- empty hall plan
    local pv = Slots.plan_view(ctx)
    check(pv.occupied == 0 and #pv.ids == 0, "empty plan")
    check(#M.keys() == 1, "fresh store only meta key: " .. table.concat(M.keys(), ","))
    -- stale hold before commit: hold -> reload -> cleared
    local okh = Slots.write_hold(ctx, "R02", "rid-A", { now = 1001 })
    check(okh, "write_hold")
    check(M.get(Slots.slot_key("R02")).st == "hold", "hold stored")
    local ctx2 = Slots.boot({ now = 1002 })
    check(ctx2.mode == "ready" and ctx2.records["R02"] == nil and ctx2.holds["R02"] == nil, "stale hold cleared on boot")
    check(M.get(Slots.slot_key("R02")) == nil, "stale hold key removed")
    -- hold -> commit (same rid) -> occupied
    check(Slots.write_hold(ctx2, "R02", "rid-A", { now = 1003 }), "hold again")
    local rec2 = Slots.record_from_capture(snap, { slot = "R02", rid = "rid-A", rest = 0.272, src = "film", now = 1004 })
    local okc, ec = Slots.commit_park(ctx2, "R02", rec2, { rid = "rid-A", now = 1004 })
    check(okc and ctx2.records["R02"] ~= nil and ctx2.occupied == 1, "commit_park after hold: " .. tostring(ec))
    check(M.get(Slots.slot_key("R02")).st == "parked" and M.get(Slots.slot_key("R02")).rid == "rid-A", "parked record stored")
    -- second park on occupied slot refused (no overwrite)
    local rec3 = Slots.record_from_capture(snap, { slot = "R02", rid = "rid-B", rest = 0.28, src = "park", now = 1005 })
    local okc2, ec2 = Slots.commit_park(ctx2, "R02", rec3, { now = 1005 })
    check(not okc2 and ec2 == "slot_occupied", "occupied slot refuses overwrite: " .. tostring(ec2))
    check(M.get(Slots.slot_key("R02")).rid == "rid-A", "old record intact")
    -- reload sees exactly 1 occupied, same rid
    local ctx3 = Slots.boot({ now = 1006 })
    check(ctx3.mode == "ready" and ctx3.occupied == 1 and ctx3.records["R02"].rid == "rid-A", "reload sees parked record")
    -- 30 records projection under mock limits (node + byte)
    local okall, last = true, nil
    for row = 1, 15 do
        for _, side in ipairs({ "L", "R" }) do
            local id = string.format("%s%02d", side, row)
            if id ~= "R02" then
                local r = Slots.record_from_capture(snap, { slot = id, rid = "rid-" .. id, rest = 0.272, src = "film", now = 1100 })
                local okp, ep = Slots.commit_park(ctx3, id, r, { now = 1100 })
                if not okp then okall = false; last = id .. ":" .. tostring(ep) end
            end
        end
    end
    check(okall and ctx3.occupied == 30, "30 records fit mock store (64KiB/1024 nodes): " .. tostring(last))
    note(string.format("30 records -> store bytes=%d, keys=%d, sets=%d", #M._enc(M.data), #M.keys(), M.sets))
    check(#M._enc(M.data) <= 65536, "store <= 64 KiB: " .. tostring(#M._enc(M.data)))
    check(#M.keys() <= 256, "keys <= 256")
    -- 同槽位替换（例如自动校准 fit 后走 commit_park）：必须带旧 rid 才允许；占用数不变
    local prevL15 = ctx3.records["L15"].rid
    local recL15new = Slots.record_from_capture(snap, { slot = "L15", rid = "rid-L15-new", rest = 0.272, src = "park", now = 1101 })
    local okx, exx = Slots.commit_park(ctx3, "L15", recL15new, { replace_rid = prevL15, now = 1101 })
    check(okx == true and ctx3.records["L15"].rid == "rid-L15-new" and ctx3.occupied == 30, "replace own record allowed: " .. tostring(exx))
    -- 写失败注入：旧记录必须原样保留
    M.fail_set = Slots.slot_key("L14")
    local prevL14 = M.get(Slots.slot_key("L14")).rid
    local recL14 = Slots.record_from_capture(snap, { slot = "L14", rid = "rid-L14-new", rest = 0.272, src = "park", now = 1200 })
    local okf, ef = Slots.commit_park(ctx3, "L14", recL14, { replace_rid = prevL14, now = 1200 })
    check(not okf and tostring(ef):find("write:") ~= nil, "write failure surfaces: " .. tostring(ef))
    check(M.get(Slots.slot_key("L14")).rid == prevL14, "write failure leaves old record intact")
    M.fail_set = nil
    -- readback mismatch -> rollback：写 L13 成功后第一次读回被篡改（只触发一次），应回滚到旧记录
    local prevL13 = M.get(Slots.slot_key("L13")).rid
    local tamper_used = false
    M.on_set = function(k)
        if k == Slots.slot_key("L13") and not tamper_used then tamper_used = true; M.tamper_key = k end
    end
    local recL13 = Slots.record_from_capture(snap, { slot = "L13", rid = "rid-L13-new", rest = 0.272, src = "park", now = 1201 })
    local okrb, erb = Slots.commit_park(ctx3, "L13", recL13, { replace_rid = prevL13, now = 1201 })
    M.on_set = nil
    check(not okrb and tostring(erb):find("readback_mismatch") ~= nil, "readback mismatch detected: " .. tostring(erb))
    check(M.get(Slots.slot_key("L13")).rid == prevL13, "readback mismatch rolled back to old record")
    check(ctx3.records["L13"].rid == prevL13, "ctx not updated on failed readback")

    -- T4 take: begin -> parked stays; abort -> parked stays; commit -> cleared; crash before commit -> parked wins
    local tctx = ctx3
    local okbt = Slots.begin_take(tctx, "R02", "rid-A", { now = 1300 })
    check(okbt and M.get(Slots.TX_KEY).op == "take" and M.get(Slots.slot_key("R02")) ~= nil, "begin_take: record kept")
    local ctxT = Slots.boot({ now = 1301 })      -- 模拟取车中途崩溃
    check(ctxT.records["R02"] ~= nil and ctxT.tx == nil, "crash during take -> parked wins, tx cleared")
    check(Slots.begin_take(tctx, "R02", "rid-A", { now = 1302 }), "begin_take again")
    check(Slots.abort_take(tctx) == true and M.get(Slots.slot_key("R02")) ~= nil, "abort_take keeps record")
    check(Slots.begin_take(tctx, "R02", "rid-A", { now = 1303 }), "begin_take 3")
    local okct, ect = Slots.commit_take(tctx, "R02", "rid-A")
    check(okct and M.get(Slots.slot_key("R02")) == nil and M.get(Slots.TX_KEY) == nil and tctx.records["R02"] == nil, "commit_take clears slot+tx: " .. tostring(ect))
    local ctxT2 = Slots.boot({ now = 1304 })
    check(ctxT2.occupied == 29, "reload after take: 29 occupied, got " .. tostring(ctxT2.occupied))

    -- T5 move + crash recovery (3 windows)
    local c = ctxT2
    local okmv, emv = Slots.move(c, "L14", "R02", { now = 1400 })
    check(okmv and c.records["R02"] ~= nil and c.records["L14"] == nil and M.get(Slots.TX_KEY) == nil, "move: " .. tostring(emv))
    check(M.get(Slots.slot_key("R02")).rid == "rid-L14" and M.get(Slots.slot_key("L14")) == nil, "move storage state")
    -- crash window A: tx + from only (to not written)
    local fr = copy(M.get(Slots.slot_key("R02")))
    local tx = { v = 2, op = "move", from = "R02", to = "L14", rid = fr.rid, t = 1401 }; tx.chk = Slots.tx_chk(tx)
    M.set(Slots.slot_key("L14"), fr); M.remove(Slots.slot_key("R02")); M.set(Slots.TX_KEY, tx)   -- from gone, to gone? simulate: put tx+from only:
    M.remove(Slots.slot_key("L14")); M.set(Slots.slot_key("R02"), fr)
    local cA = Slots.boot({ now = 1402 })
    check(cA.records["L14"] ~= nil and cA.records["R02"] == nil and M.get(Slots.TX_KEY) == nil, "tx recover A (from only): replay to, clear from")
    -- crash window B: tx + both records
    local fr2 = copy(M.get(Slots.slot_key("L14")))
    local tx2 = { v = 2, op = "move", from = "L14", to = "R02", rid = fr2.rid, t = 1403 }; tx2.chk = Slots.tx_chk(tx2)
    M.set(Slots.slot_key("R02"), fr2); M.set(Slots.slot_key("L14"), fr2); M.set(Slots.TX_KEY, tx2)
    local cB = Slots.boot({ now = 1404 })
    check(cB.records["R02"] ~= nil and cB.records["L14"] == nil and M.get(Slots.slot_key("L14")) == nil and M.get(Slots.TX_KEY) == nil, "tx recover B (both): keep to, clear from")
    -- crash window C: tx only
    local tx3 = { v = 2, op = "move", from = "R02", to = "L14", rid = "rid-X", t = 1405 }; tx3.chk = Slots.tx_chk(tx3)
    M.set(Slots.TX_KEY, tx3)
    local cC = Slots.boot({ now = 1406 })
    check(M.get(Slots.TX_KEY) == nil and cC.tx_blocked == false, "tx recover C (neither): drop tx")
    -- invalid tx -> blocked, no writes
    M.set(Slots.TX_KEY, { v = 2, op = "move", from = "R02", to = "L14", rid = "x", t = 1, chk = 1 })
    local cD = Slots.boot({ now = 1407 })
    check(cD.tx_blocked == true and M.get(Slots.TX_KEY) ~= nil, "invalid tx -> blocked and kept")
    M.remove(Slots.TX_KEY)

    -- T6 legacy migration
    local M2 = make_mock(); Slots.use_store(M2)
    local legacy = copy(snap); legacy.parked = true
    M2.data[Slots.LEGACY_KEY] = legacy
    local lc = Slots.boot({ now = 2000 })
    check(lc.mode == "fresh" and lc.legacy ~= nil, "legacy fresh boot")
    check(Slots.init_store(lc) == true, "legacy init meta")
    local okmg, rmg = Slots.migrate_legacy(lc, { slot = "R02", rest = 0.272, now = 2001 })
    check(okmg and lc.records["R02"] ~= nil and lc.records["R02"].mods == rec.mods and lc.records["R02"].fit.rest == 0.272, "migrate legacy -> R02: " .. tostring(rmg))
    check(M2.get(Slots.LEGACY_KEY) ~= nil, "legacy key kept after migration")
    local lc2 = Slots.boot({ now = 2002 })
    check(lc2.occupied == 1 and lc2.migrated == nil, "legacy key ignored once meta+record exist")
    -- meta 已存在但 R02 还空（例如上次只建了 meta）：ready 模式也要把 legacy 暴露给 controller 去迁移
    local M2b = make_mock(); Slots.use_store(M2b)
    M2b.data[Slots.META_KEY] = new_meta(); M2b.data[Slots.LEGACY_KEY] = legacy
    local lc2b = Slots.boot({ now = 2003 })
    check(lc2b.mode == "ready" and lc2b.legacy ~= nil and lc2b.records["R02"] == nil, "ready boot exposes legacy for migration")
    local okm2b, mm2b = Slots.migrate_legacy(lc2b, { slot = "R02", rest = 0.272, now = 2004 })
    check(okm2b and lc2b.records["R02"] ~= nil and #mm2b.mods / 8 == 6, "ready-mode legacy migration works")
    -- legacy parked=false is refused
    local M3 = make_mock(); Slots.use_store(M3)
    local legacy2 = copy(snap); legacy2.parked = false; M3.data[Slots.LEGACY_KEY] = legacy2
    local lc3 = Slots.boot({ now = 2100 }); Slots.init_store(lc3)
    local okmg2, emg2 = Slots.migrate_legacy(lc3, { now = 2101 })
    check(not okmg2 and tostring(emg2):find("legacy_not_parked") ~= nil and lc3.occupied == 0, "legacy parked=false refused: " .. tostring(emg2))

    -- T7 read-only / corrupt / incompatible
    local M4 = make_mock(); M4.frozen = true; Slots.use_store(M4)
    local rc = Slots.boot({ now = 3000 })
    check(rc.mode == "unreadable" and rc.writable == false, "frozen storage -> unreadable, no writes: " .. tostring(rc.mode))
    local M5 = make_mock(); Slots.use_store(M5)
    M5.data[Slots.META_KEY] = { v = 2, schema = "other", site = "city" }
    local ic = Slots.boot({ now = 3001 })
    check(ic.mode == "incompatible" and ic.writable == false, "wrong meta -> incompatible")
    local M6 = make_mock(); Slots.use_store(M6)
    M6.data[Slots.slot_key("R02")] = copy(rec)
    local oc = Slots.boot({ now = 3002 })
    check(oc.mode == "incompatible", "slot keys without meta -> incompatible")
    local M7 = make_mock(); Slots.use_store(M7)
    M7.data[Slots.META_KEY] = new_meta()
    local badrec = copy(rec); badrec.mods = "zzzz"
    M7.data[Slots.slot_key("R02")] = badrec
    local qc = Slots.boot({ now = 3003 })
    check(qc.mode == "ready" and qc.records["R02"] == nil and qc.quarantine["R02"] ~= nil, "corrupt record quarantined, not dropped")
    check(M7.get(Slots.slot_key("R02")) ~= nil, "corrupt record left on disk")

    -- T8 update_fit + gate table
    local M8 = make_mock(); Slots.use_store(M8)
    local c8 = Slots.boot({ now = 4000 }); Slots.init_store(c8)
    local r8 = Slots.record_from_capture(snap, { slot = "R02", rid = "rid-fit", rest = 0.272, src = "film", now = 4001 })
    M8.set(Slots.slot_key("R02"), r8); c8 = Slots.boot({ now = 4002 })
    local okuf, ruf = Slots.update_fit(c8, "R02", "rid-fit", 0.281, "auto", { now = 4003 })
    check(okuf and c8.records["R02"].fit.rest == 0.281 and c8.records["R02"].fit.src == "auto", "update_fit: " .. tostring(ruf))
    check(Slots.update_fit(c8, "R02", "wrong-rid", 0.29, "auto") == false, "update_fit rid guard")
    local g = Slots.gate_table({ phase = "loading", inside = true, occupied = 30, ready = 7, failed = 0, blocked = 0, elapsed = 1.234 })
    check(g.phase == "loading" and g.pending == 23 and g.all_ok == false and count_nodes(g) <= 1024, "gate_table loading")
    local g2 = Slots.gate_table({ phase = "settled", inside = true, occupied = 30, ready = 30, failed = 0, blocked = 0 })
    check(g2.phase == "settled" and g2.all_ok == true and g2.pending == 0, "gate_table settled")

    Slots.use_store(nil)
    return #fails == 0, fails, { passed = npass, notes = notes }
end
-- V2.1.1 isolated display. Session-only reuse, F3/F4 on foot.
local G30 = {}
G30.CFG = {
    verify_budget = 1,          -- 每 tick 最多做 1 辆活车 capture 校验，避免 30 辆同帧卡顿
    verify_retries = 2,
    verify_retry_gap = 0.35,
    spawn_radius = 2.2,         -- 邻车 6.5 m，2.2 m 不会误认邻车（与单车 locate_radius 一致）
    any_radius = 2.0,           -- 槽内任何车辆（含未知车）-> 不盲目生成
    progress_gap = 0.5,
    settle_grace = 0.25,        -- settle：先等 0.25s 再判断静止
    settle_eps = 0.004,         -- 0.25s 内 z 变化 < 4 mm 视为落定
    settle_stable = 0.25,
    legacy_rest = 0.272,        -- 旧 lab20_snapshot -> R02 的已知车高（单测实测）
    hud = true,                 -- 可关：只在 on_hud 画两行 ASCII 进度（不调 native，不依赖字体）
    capture_verify = true,      -- true=完整 capture 比对；false 仅位姿/血量（不建议）
}

-- City-gallery gate / phone drop point (shared by recovery, deposit and phone delivery).
local gx,gy,gz,gh=-481.03,1121.08,2.17,5.90
local dx,dy=gx+6*math.sin(gh),gy-6*math.cos(gh)

-- ---------------------------------------------------------------------------
-- 基础 native 包装（与 single20 controller 的写法一致）
-- ---------------------------------------------------------------------------
local N30 = vise.native.call
local FLOOR = Slots.FLOOR_Z

local function log30(s) vise.log("[G30] " .. tostring(s)) end

-- V2.4.2 UX dependencies (VISE lib): native world prompts (roof / door) and minimap blips.
local GUI, PH = nil, nil
do
    local ok1, m1 = pcall(require, "game_ui"); if ok1 then GUI = m1 end
    local ok2, m2 = pcall(require, "prompt_helpers"); if ok2 then PH = m2 end
end
local function clock30()
    if type(vise.time) == "table" and type(vise.time.clock) == "function" then
        local ok, t = pcall(vise.time.clock)
        if ok and type(t) == "number" then return t end
    end
    return 0
end
G30.clock = clock30

local function live30(h)
    return h ~= nil and vise.native.handle_valid(h) and N30("ENTITY::DOES_ENTITY_EXIST", "h->b", h) == true
end
local function pos30(h)
    local x, y, z = N30("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
    return x, y, z
end
local function heading30(h) return N30("ENTITY::GET_ENTITY_HEADING", "h->f32", h) end
local function body30(h) return N30("VEHICLE::GET_VEHICLE_BODY_HEALTH", "h->f32", h) end
local function model30(h) return N30("ENTITY::GET_ENTITY_MODEL", "h->u64", h) end
local function speed30(h) return N30("ENTITY::GET_ENTITY_SPEED", "h->f32", h) or 0 end

-- GET_CLOSEST_VEHICLE(v3, radius, model(u64; 0=any), flags=70)。flags=70 是 build.py 对 source.luau 的现有补丁。
local function near30(x, y, z, radius, model)
    local h = N30("VEHICLE::GET_CLOSEST_VEHICLE", "v3,f32,u64,i32->h", x, y, z, radius, model or 0, 70)
    if live30(h) then return h end
    return nil
end

local function same_model(a, b)
    if a == nil or b == nil then return false end
    return string.upper(tostring(a)) == string.upper(tostring(b))
end

-- 模型尺寸 min.z：parts.luau 已证明 "u64,buf,buf->" 可用；reference/film/rest3.luau 对 30 款车用过。
-- 读不到就返回 nil（fit_plan 会退回记录的 rest 并标 unchecked）。
local function dims_minz(model_hash)
    local ok, lo, hi = pcall(function()
        local lo, hi = buffer.create(16), buffer.create(16)
        N30("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", model_hash, lo, hi)
        return lo, hi
    end)
    if not ok or lo == nil then return nil end
    local mz = buffer.readf32(lo, 8)
    if type(mz) ~= "number" or mz ~= mz then return nil end
    return mz
end

-- V2.4.2 helpers live in one table to keep the main chunk under Luau's 200-local-register cap.
local V242 = {}
-- Tyre-ground correction. Old seed fit.rest values were allowed to sit with the model bbox
-- bottom as much as 16 cm UNDER the floor (low = rest + minz in [-.162,+.014]), which looked
-- like half-buried tyres. Normalise each car to low = -0.002 m (2 mm); raise only.
function V242.fit_low_for(rec)
    if type(rec) ~= "table" or type(rec.fit) ~= "table" or not is_finite(rec.fit.rest) then return nil end
    local mz = dims_minz(rec.model)
    if not (is_finite(mz) and mz < 0 and mz > -3) then return nil end
    return rec.fit.rest + mz, mz
end
function V242.fit_target_rest(mz)
    if not (is_finite(mz) and mz < 0 and mz > -3) then return nil end
    return tonumber(string.format("%.3f", -mz - 0.002))
end
-- V2.4.2 road-node probes for phone delivery drop.
function V242.readRoadNode(x, y, z)
    local pb, hb = buffer.create(16), buffer.create(16)
    local ok, res = pcall(N30, "PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING", "v3,buf,buf,i32,f32,b->b", x, y, z, pb, hb, 1, 3.0, true)
    if not ok or res ~= true then return nil, tostring(res) end
    return { x = buffer.readf32(pb, 0), y = buffer.readf32(pb, 4), z = buffer.readf32(pb, 8), hd = buffer.readf32(hb, 0) }
end
function V242.groundZAt(x, y, z)
    local gb, nb = buffer.create(16), buffer.create(16)
    local ok, res = pcall(N30, "MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", x, y, z, gb, nb)
    if ok and res == true then
        local gz2 = buffer.readf32(gb, 0)
        if is_finite(gz2) then return gz2 end
    end
    return nil
end
function V242.logRoadProbe(tag, x, y, z)
    local node, err = V242.readRoadNode(x, y, z)
    local gz2 = V242.groundZAt(x, y, z)
    if node then
        log30(string.format("ROADPROBE %s at=%.2f,%.2f,%.2f node=%.2f,%.2f,%.2f hd=%.3f gz=%s", tag, x, y, z, node.x, node.y, node.z, node.hd, tostring(gz2)))
    else
        log30(string.format("ROADPROBE %s at=%.2f,%.2f,%.2f FAIL=%s gz=%s", tag, x, y, z, tostring(err), tostring(gz2)))
    end
end
-- V2.4.3 local road search. Keep the fixed drop only for hall exits.
V242.GATE_DROP = { x = dx, y = dy, z = gz, hd = (gh + math.pi) % (2 * math.pi), src = "gate" }
function V242.chooseRoadDrop(px,py,pz,clear)
    local best,dist,seen=nil,math.huge,{}
    local function candidate(x,y)
        local n=V242.readRoadNode(x,y,pz)
        if not n or not (is_finite(n.x) and is_finite(n.y) and is_finite(n.z) and is_finite(n.hd)) then return end
        local key=string.format("%.1f:%.1f:%.1f",n.x,n.y,n.z)
        if seen[key] then return end
        seen[key]=true
        local dd=(px-n.x)^2+(py-n.y)^2
        if dd<6^2 or dd>30^2 or dd>=dist or math.abs(n.z-pz)>5 or Slots.in_hall(n.x,n.y,n.z) then return end
        local z=V242.groundZAt(n.x,n.y,n.z+1.5)
        if z and (math.abs(z-n.z)>1.6 or math.abs(z-pz)>5) then return end
        n.z=z or n.z
        if not clear(n.x,n.y,n.z) then return end
        best,dist=n,dd
    end
    candidate(px,py)
    for _,r in ipairs({9,18,27}) do
        for i=0,7 do
            local a=i*math.pi/4
            candidate(px+math.cos(a)*r,py+math.sin(a)*r)
        end
        if dist<=12^2 then break end
    end
    if not best then return nil end
    local res=best
    res.d=math.sqrt(dist);res.src="road_node"
    log30(string.format("ROADDROP phone from=%.2f,%.2f -> %.2f,%.2f,%.2f hd=%.3f d=%.1f",px,py,res.x,res.y,res.z,res.hd,res.d))
    return res
end

-- 显示/隐藏：与 single20 的 show() 完全相同的三件套（冻结、可见、碰撞）。隐藏只是复用，不宣称卸载。
local function apply_show(h, on)
    if not live30(h) then return false end
    N30("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
    N30("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, on)
    N30("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", h, on, on, false)
    return true
end

local function place30(h, def, z)
    N30("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
    N30("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, def.x, def.y, z, false, false, false, 0)
    N30("ENTITY::SET_ENTITY_HEADING", "h,f32->", h, def.hd)
    N30("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", h, 0, 0, 0)
end

-- ---------------------------------------------------------------------------
-- 运行状态
--   run.phase: "boot" -> "idle" | "loading" -> "settled" -> "away" -> "loading" ...
--   gate 只认 phase=="settled"（inside 时才可能 settled）。"away/idle" 时 studio 自己也 inactive。
-- ---------------------------------------------------------------------------
local ctx = nil
local cars = {}          -- [slotId] = { id, def, rec, exp, state, handle, job, rest, minz, needs_settle, ... }
local order = {}         -- 占用槽位（ORDER 顺序：靠入口先出现）
local run = {
    phase = "boot", inside = false, occupied = 0, ready = 0, failed = 0, blocked = 0,
    now = 0,              -- 自己累加的 dt 单调时钟（不依赖 os.clock/vise.time.clock 的口径）
    away_hidden = false,  -- loading 中离馆时记录“已隐藏”，再进时把 ready 车重新显示
    started = nil, settled = nil, elapsed = 0, entry = 0, error = nil, degraded = nil,
    last_progress_log = -1, last_progress_sig = "",
}

local function recompute_elapsed()
    if run.started ~= nil then
        local endt = run.settled or run.now
        run.elapsed = math.max(0, endt - run.started)
    end
end

local film={}
local function endFilm(reason)
    if not film.name then return end
    if reason=="ready" then reason="done" end
    vise.log(string.format("[CUT221] %s %s %.2fs frames=%d missing=%d",film.name,reason,film.t,film.count,film.miss))
    if film.ped then pcall(vise.native.call,"ENTITY::FREEZE_ENTITY_POSITION","h,b->",film.ped,false) end
    film={}
end
local function flag()
    return vise.exports.has("g30.shutter.visible")
end
local function coveredNow()
    if film.confirmed then return true end
    if film.clear and flag() and film.t>=.18 then
        film.confirmed=true
        vise.log(string.format("[MASK221] covered %.3f",film.t))
        return true
    end
    return false
end
local function beginFilm(name)
    endFilm("replace")
    film={name=name,clear=not flag(),t=0,count=0,miss=0}
    local ok,played=pcall(vise.audio.play,"g30_shutter221/"..name..".wav")
    vise.log("[CUT221] start "..name.." audio="..tostring(ok and played))
end
local function holdPed(p)
    if film.name and not film.ped and not vise.native.call("ENTITY::IS_ENTITY_IN_AIR","h->b",p) then
        film.ped=p
        vise.native.call("ENTITY::FREEZE_ENTITY_POSITION","h,b->",p,true)
    end
end
local function updateFilm(dt)
    if not film.name then return end
    film.t+=math.max(dt or .016,0)
    if film.fade then
        if film.t-film.fade>=.36 then endFilm("ready") end
    elseif film.t>32 then endFilm("timeout") end
end
local function releaseFilm()
    if film.name and film.t>=8 and not film.fade then
        if film.name=="REVEAL" then
            pcall(vise.native.call,"CAMERA::_CUT_GAMEPLAY_CAM_TO_RELATIVE_HEADING_AND_PITCH","f32,f32->",0,-.055)
        end
        film.fade=film.t
        vise.log("[CUT221] "..film.name.." ready fade")
    end
end
local function drawFilm()
    if not film.name then return end
    local w,h=vise.ui.viewport_size()
    local a=film.fade and math.clamp(1-(film.t-film.fade)/.36,0,1) or 1
    vise.ui.draw_rect(0,0,w,h,0,0,0,a,0)
    if film.t<8 then
        local scale=math.min(w/1280,h/720)
        local i=math.min(192,math.floor(film.t*24)+1)
        local path=string.format("g30_shutter221/%s-%03d.jpg",film.name,i)
        local ok=vise.ui.draw_image(path,(w-1280*scale)/2,(h-720*scale)/2,1280*scale,720*scale,1,1,1,math.min(1,(8-film.t)*3))
        if i~=film.last then
            film.last=i
            if ok then film.count+=1 else film.miss+=1 end
        end
    elseif not film.fade then
        local q=(film.t%1.4)/1.4
        vise.ui.draw_rect(w/2-72,h*.88,144,2,.2,.2,.2,1,0)
        vise.ui.draw_rect(w/2-72+108*(.5-.5*math.cos(q*6.28318)),h*.88,36,2,.85,.89,.93,1,0)
    end
end
local function streamed(h)
    return vise.native.call("ENTITY::HAS_COLLISION_LOADED_AROUND_ENTITY","h->b",h)==true
       and not vise.native.call("DLC::GET_IS_LOADING_SCREEN_ACTIVE","->b")
end

local function gate_fn()
    recompute_elapsed()
    local g = Slots.gate_table(run)
    g.cut=film.name~=nil;g.fullFade=true
    if run.error ~= nil then g.error = tostring(run.error) end
    return g
end

local function set_hud(text, sub)
    G30._hud = { text = text, sub = sub }
end

-- 进度日志：只在计数变化且间隔 >= progress_gap 时打；终态立即打。
local function progress_log(force)
    recompute_elapsed()
    local pending = math.max(0, run.occupied - run.ready - run.failed)
    local sig = string.format("%d/%d/%d/%d", run.ready, run.failed, pending, run.occupied)
    local now = run.now
    if not force and sig == run.last_progress_sig then return end
    if not force and (now - run.last_progress_log) < G30.CFG.progress_gap then return end
    run.last_progress_sig = sig
    run.last_progress_log = now
    log30(string.format("PROGRESS ready=%d/%d failed=%d pending=%d blocked=%d t=%.2f",
        run.ready, run.occupied, run.failed, pending, run.blocked, run.elapsed or 0))
    if run.phase == "loading" then
        set_hud(string.format("GALLERY 30  loading %d / %d", run.ready + run.failed, run.occupied),
            run.blocked > 0 and ("blocked " .. run.blocked) or nil)
    end
end

local function mark_failed(c, reason)
    if c.state == "failed" then return end
    c.handle = nil
    c.state = "failed"
    c.errs = c.errs or {}
    c.errs[#c.errs + 1] = tostring(reason)
    run.failed = run.failed + 1
    log30(string.format("CAR FAILED slot=%s rid=%s err=%s", c.id, tostring(c.rec and c.rec.rid), tostring(reason)))
end

-- 本脚本在 VISE 里的 tick 开销 / Lua 内存（vise.perf.stats；不是游戏 FPS/显存）
local function log_script_perf(tag)
    if type(vise.perf) ~= "table" or type(vise.perf.stats) ~= "function" then return end
    local ok, st = pcall(vise.perf.stats)
    if not ok or type(st) ~= "table" then return end
    local me = nil
    for _, s in ipairs(type(st.scripts) == "table" and st.scripts or {}) do
        if type(s) == "table" and type(s.name) == "string" and s.name:find("single20", 1, true) then me = s; break end
    end
    me = me or ((type(st.scripts) == "table") and st.scripts[1] or nil)
    if me then
        log30(string.format("PERF %s avg_ms=%.3f max_ms=%.3f memory_kb=%.1f total_avg_ms=%.3f", tag or "ready",
            tonumber(me.avg_ms) or -1, tonumber(me.max_ms) or -1, tonumber(me.memory_kb) or -1, tonumber(st.total_avg_ms) or -1))
    end
end

local function finish_load()
    run.settled = run.now
    recompute_elapsed()
    local all_ok = (not run.error and run.failed == 0 and run.blocked == 0 and run.ready == run.occupied)
    if run.inside then run.phase = "settled" else run.phase = "away" end
    log30(string.format((all_ok and "READY " or "BLOCKED ") .. "%d/%d failed=%d blocked=%d t=%.2f%s", run.ready, run.occupied, run.failed, run.blocked,
        run.elapsed, all_ok and "" or " DEGRADED"))
    for _, id in ipairs(order) do
        local c = cars[id]
        if c.state == "failed" then
            log30(string.format("FAILED SLOT %s rid=%s errs=%s", id, tostring(c.rec and c.rec.rid), table.concat(c.errs or {}, " | "):sub(1, 300)))
        end
    end
    progress_log(true)
    log_script_perf("ready")
    if all_ok then
        set_hud(nil, nil)
    else
        set_hud(string.format("GALLERY 30  ready %d / %d", run.ready, run.occupied),
            string.format("failed %d  blocked %d", run.failed, run.blocked))
    end
end

-- ---------------------------------------------------------------------------
-- 启动：读存储（fresh/ready/unreadable/incompatible）+ 迁移旧 lab20_snapshot
-- ---------------------------------------------------------------------------
-- ============================================================================
-- V2.4: 单车借出 / 首次存车事务与启动恢复
-- 规则：不静默覆盖。任何冲突都会保留 loan/deposit 证据、把 ctx.writable=false，
-- 并进入 run.recovery；fleet 返回 status="recovery"，手机与 HUD 均提示待恢复。
-- ============================================================================
local loanKey=Slots.LOAN_KEY
local legacyLoanKey=Slots.LEGACY_LOAN_KEY
local depositKey=Slots.DEPOSIT_KEY

local function recovery_fail(kind, detail, extra)
    local r = { kind = tostring(kind), detail = tostring(detail or ""), t = run.now }
    if type(extra) == "table" then for k,v in pairs(extra) do r[k] = v end end
    run.recovery = r
    if ctx then ctx.writable = false end
    log30(string.format("RECOVER CONFLICT kind=%s detail=%s", r.kind, r.detail))
    return false
end

local function clear_loan_keys()
    for _, k in ipairs({ loanKey, legacyLoanKey }) do
        if Slots.store.get(k) ~= nil then
            local ok = Slots.store.remove(k)
            if not ok or Slots.store.get(k) ~= nil then return false, k end
        end
    end
    return true
end

local function parse_loan(raw, src)
    if type(raw) ~= "table" then return nil, "loan_not_table" end
    if raw.v ~= nil and raw.v ~= 1 then return nil, "loan_bad_version" end
    local id = raw.id or raw.slot
    if type(id) ~= "string" or not BY_ID[id] then return nil, "loan_bad_slot" end
    local rec = raw.rec
    if type(rec) ~= "table" then return nil, "loan_missing_record" end
    local ok, err = Slots.validate_record(rec)
    if not ok or rec.st ~= "parked" then return nil, "loan_record:" .. tostring(err or "not_parked") end
    if raw.rid ~= nil and raw.rid ~= rec.rid then return nil, "loan_rid_mismatch" end
    return { id = id, rec = rec, rid = rec.rid, last = raw.last, t = raw.t, src = src }
end

-- Outside-only search: never match the gallery's own parked cars (they live in the hall,
-- Slots.in_hall filters them out). A same-model vehicle near the loan's last position,
-- the drop point, the gate, or the player is not proven to be ours, so it is a conflict
-- (safe failure, no duplicate park/spawn).
local function closest_same_model(x, y, z, r, model)
    local ok, h = pcall(N30, "VEHICLE::GET_CLOSEST_VEHICLE", "v3,f32,u64,i32->h", x, y, z, r, model or 0, 70)
    if ok and live30(h) and same_model(model30(h), model) then return h end
    local ok2, h2 = pcall(N30, "VEHICLE::GET_CLOSEST_VEHICLE", "v3,f32,u64,i32->h", x, y, z, r, 0, 70)
    if ok2 and live30(h2) and same_model(model30(h2), model) then return h2 end
    return nil
end

local function find_same_outside(model, last)
    local pts = {}
    if type(last) == "table" and is_finite(last.x) and is_finite(last.y) and is_finite(last.z)
        and not Slots.in_hall(last.x, last.y, last.z) then
        pts[#pts + 1] = { last.x, last.y, last.z, 90, "last" }
    end
    if not Slots.in_hall(dx, dy, gz) then pts[#pts + 1] = { dx, dy, gz, 80, "drop" } end
    pts[#pts + 1] = { gx, gy, gz, 80, "gate" }
    local p = N30("PLAYER::PLAYER_PED_ID", "->h")
    if live30(p) then
        local x, y, z = pos30(p)
        if x and not Slots.in_hall(x, y, z) then
            local vh = N30("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", p, false)
            if live30(vh) and same_model(model30(vh), model) then return { h = vh, where = "player_car" } end
            pts[#pts + 1] = { x, y, z, 60, "player" }
        end
    end
    for _, c in ipairs(pts) do
        local h = closest_same_model(c[1], c[2], c[3], c[4], model)
        if h then return { h = h, where = c[5], x = c[1], y = c[2], z = c[3] } end
    end
    return nil
end

-- Boot recovery of an unreturned loan. Order of checks:
--   1) loan shape / record checksum valid? no -> conflict (keep raw, no writes)
--   2) original slot already has same rid? -> keep that record (return committed),
--      remove stale loan; if it has another rid -> slot_occupied conflict
--   3) any still-valid same-model entity outside (last pos / drop / gate / player)?
--      -> outside_entity_present conflict; keep both, do not spawn a twin
--   4) otherwise safely park the saved pre-loan record back to the original slot;
--      readback; only then clear loan. Failure -> conflict.
local function recoverLoan()
    local raw = Slots.store.get(loanKey); local src = loanKey
    if raw == nil then raw = Slots.store.get(legacyLoanKey); src = legacyLoanKey end
    if raw == nil then return true end
    local item, why = parse_loan(raw, src)
    if not item then return recovery_fail("loan_invalid", tostring(why) .. " src=" .. src, { loan_src = src }) end
    local last_txt = "-"
    if type(item.last) == "table" then last_txt = string.format("%.1f,%.1f,%.1f", item.last.x or 0, item.last.y or 0, item.last.z or 0) end
    log30(string.format("RECOVER begin src=%s slot=%s rid=%s last=%s", src, item.id, item.rid, last_txt))
    local skey = Slots.slot_key(item.id)
    local disk = Slots.store.get(skey)
    if disk ~= nil then
        if type(disk) == "table" and disk.st == "parked" and disk.rid == item.rid then
            if Slots.same_record(disk, item.rec) then
                log30("RECOVER " .. item.id .. " stale-loan-cleared (record still parked)")
            else
                log30("RECOVER " .. item.id .. " returned-record-kept (newer record same rid)")
            end
            local ok, k = clear_loan_keys()
            if not ok then return recovery_fail("loan_clear_failed", tostring(k)) end
            return true
        end
        return recovery_fail("slot_occupied",
            "slot=" .. item.id .. " has different rid=" .. tostring(type(disk) == "table" and disk.rid or "?"),
            { slot = item.id, rid = item.rid, other_rid = type(disk) == "table" and disk.rid or nil })
    end
    local hit = find_same_outside(item.rec.model, item.last)
    if hit then
        local hx, hy, hz = pos30(hit.h)
        return recovery_fail("outside_entity_present",
            string.format("slot=%s rid=%s outside=%s h=%s pos=%.1f,%.1f,%.1f", item.id, item.rid, hit.where,
                tostring(hit.h), hx or 0, hy or 0, hz or 0),
            { slot = item.id, rid = item.rid, outside = hit.where, outside_handle = hit.h })
    end
    local ok, err = Slots.commit_park(ctx, item.id, item.rec, { now = Slots.now() })
    if not ok then return recovery_fail("restore_failed", tostring(err), { slot = item.id, rid = item.rid }) end
    local got = Slots.store.get(skey)
    if not Slots.same_record(got, item.rec) then
        return recovery_fail("restore_readback_mismatch", "slot=" .. item.id, { slot = item.id, rid = item.rid })
    end
    local okc, k = clear_loan_keys()
    if not okc then return recovery_fail("loan_clear_failed", tostring(k), { slot = item.id, rid = item.rid }) end
    log30(string.format("RECOVER %s restored-from-loan rid=%s src=%s", item.id, item.rid, src))
    return true
end

local scanIndex = 0
local recoverDeposit -- forward declaration (defined with the deposit flow below)
-- V2.4.2 fit normalisation is spread across ticks: recomputing record chk for all 30
-- cars in one tick exceeds VISE's Luau step budget (seen at fnv1a32). One car per tick.
local fitfix = nil
local function finish_boot_after_fitfix()
        local pv = Slots.plan_view(ctx)
        order = {}
        run.blocked = #pv.skipped
        for _, id in ipairs(pv.ids) do
            local rec = ctx.records[id]
            local exp, eerr = Slots.expand(rec, id)
            if exp == nil then
                run.blocked = run.blocked + 1
                log30("WARN expand failed slot=" .. id .. " " .. tostring(eerr))
            else
                cars[id] = { id = id, def = Slots.BY_ID[id], rec = rec, exp = exp, state = "pending", errs = {} }
                order[#order + 1] = id
            end
        end
        run.occupied = #order
        local skipped_txt = {}
        for _, s in ipairs(pv.skipped) do skipped_txt[#skipped_txt + 1] = s.id .. ":" .. s.reason end
        log30(string.format("BOOT mode=ready occupied=%d blocked=%d issues=%d gen=%s skipped=%s",
            run.occupied, run.blocked, #(ctx.issues or {}), tostring(ctx.meta and ctx.meta.gen), table.concat(skipped_txt, ",")))
        if #(ctx.issues or {}) > 0 then log30("BOOT issues n=" .. #ctx.issues) end
        run.phase = "idle"
        return
end
local function fitfix_step()
    local f = fitfix
    if not f or not ctx then return end
    local id = f.ids[f.i]
    local rec = ctx.records[id]
    if rec then
        local low, mz = V242.fit_low_for(rec)
        if low ~= nil and low < -0.004 then
            local nr = V242.fit_target_rest(mz)
            if nr ~= nil then
                local oldfit, oldchk, oldrest = rec.fit, rec.chk, rec.fit.rest
                rec.fit = { rest = nr, src = rec.fit.src or "film" }
                rec.chk = Slots.record_chk(rec)
                local okv = Slots.validate_record(rec)
                local wrote = okv and ctx.writable and Slots.store.set(Slots.slot_key(id), rec) == true
                if wrote then
                    local rb = Slots.store.get(Slots.slot_key(id))
                    if not (type(rb) == "table" and rb.rid == rec.rid and type(rb.fit) == "table" and rb.fit.rest == nr) then wrote = false end
                end
                if wrote then
                    ctx.records[id] = rec
                    f.n = f.n + 1
                    log30(string.format("FITFIX %s %.3f->%.3f low=%.3f", id, oldrest, nr, low))
                    if type(rec.name) == "string" and Slots.FILM_REST[rec.name] ~= nil then Slots.FILM_REST[rec.name] = nr end
                else
                    rec.fit, rec.chk = oldfit, oldchk
                    log30("FITFIX WARN skip " .. id .. " okv=" .. tostring(okv) .. " writable=" .. tostring(ctx.writable))
                end
            end
        end
    end
    f.i = f.i + 1
    if f.i > #f.ids then
        log30("FITFIX done n=" .. f.n .. " of " .. #f.ids)
        fitfix = nil
        finish_boot_after_fitfix()
    end
end

local function do_boot()
    local okb, res = true, ctx
    if not ctx then okb,res = pcall(Slots.boot,{defer=true}) end
    if not okb or type(res) ~= "table" then
        run.error = "boot_error"
        run.phase = "idle"
        log30("BLOCKED boot error: " .. tostring(res))
        return
    end
    ctx = res
    if ctx.pending then
        while scanIndex < #Slots.ORDER do
            scanIndex += 1
            local id = Slots.ORDER[scanIndex]
            local rec = ctx.records[id]
            if rec then
                local ok,why = Slots.validate_record(rec)
                if not ok then
                    ctx.records[id]=nil
                    ctx.quarantine[id]={raw=rec,err=why}
                    ctx._issue("invalid_checksum",id)
                end
                return
            end
        end
        if #ctx.issues>0 then ctx.mode="blocked" else Slots.finish_boot(ctx,{}) end
    end
    if ctx.tx_blocked or #ctx.issues>0 then ctx.mode="blocked";ctx.writable=false end
    local issues = {}
    for _, it in ipairs(ctx.issues or {}) do
        issues[#issues + 1] = it.code .. (it.detail and (":" .. tostring(it.detail)) or "")
    end
    local mode = ctx.mode
    local init_err = nil
    if mode == "fresh" then
        local oki, err = Slots.init_store(ctx)
        if oki then mode = "ready" else init_err = err; mode = ctx.mode end
    end
    if mode == "ready" then
        -- 旧单车快照迁移：只在 R02 空且 legacy.parked==true 时做一次；旧 key 保留不删（备份在 work/deepseek-v20/backups）
        if ctx.legacy ~= nil and ctx.records["R02"] == nil and ctx.migrated == nil then
            local okm, mm = Slots.migrate_legacy(ctx, { slot = "R02", rest = G30.CFG.legacy_rest, src = "legacy" })
            if okm then
                log30(string.format("MIGRATE legacy->R02 ok rid=%s mods=%d rest=%.3f", tostring(mm.rid), #mm.mods / 8, mm.fit.rest))
            else
                log30("MIGRATE skipped: " .. tostring(mm))
            end
        end
        if not recoverLoan() then
            run.phase = "idle"
            log30("RECOVERY BLOCKED " .. tostring(run.recovery and run.recovery.kind))
            return
        end
        if not recoverDeposit() then
            run.phase = "idle"
            log30("RECOVERY BLOCKED " .. tostring(run.recovery and run.recovery.kind))
            return
        end
        -- V2.4.2: queue per-car tyre-ground normalisation (one record per tick; see fitfix_step).
        local fitIds = {}
        for _, id in ipairs(Slots.ORDER) do
            local rec = ctx.records[id]
            if rec then
                local low = V242.fit_low_for(rec)
                if low ~= nil and low < -0.004 then fitIds[#fitIds + 1] = id end
            end
        end
        if #fitIds > 0 then
            fitfix = { ids = fitIds, i = 1, n = 0 }
            run.phase = "fitfix"
            log30("FITFIX begin n=" .. #fitIds)
            return
        end
        finish_boot_after_fitfix()
        return
    end
    -- Storage errors block the light cue.
    run.error = "storage_" .. tostring(mode)
    run.degraded = mode
    run.occupied, run.ready, run.failed, run.blocked = 0, 0, 0, 0
    run.phase = "idle"
    log30(string.format("BLOCKED storage mode=%s writable=false issues=%s%s", tostring(mode), table.concat(issues, ","),
        init_err and (" init=" .. tostring(init_err)) or ""))
end

-- ---------------------------------------------------------------------------
-- 加载：只处理占用槽位；槽里已有同型号车 -> 复用（verify）；有未知车 -> 失败不生成；空槽 -> V.spawn
-- ---------------------------------------------------------------------------
-- Claims live only for this instance. Reload with unknown entities requires a clean lab restart.
local claims = {}
local function safe_entity(c,h,allowDriverPed)
    if not live30(h) or not same_model(model30(h),c.rec.model) then return false end
    local x,y,z=pos30(h)
    if not x or math.abs(x-c.def.x)>0.65 or math.abs(y-c.def.y)>0.65 or math.abs(z-FLOOR)>2.5 then return false end
    for seat=-1,6 do
        local ok,p=pcall(N30,"VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",h,seat)
        if not ok then return false end
        if live30(p) then
            -- V2.4.2: seated-start is allowed only for the exact player in the driver seat.
            if not (allowDriverPed and seat == -1 and p == allowDriverPed) then return false end
        end
    end
    return true
end
local function owned(c,h,allowDriverPed)
    local q=claims[c.rec.rid]
    return q and q.id==c.id and q.h==h and safe_entity(c,h,allowDriverPed)
end
local function controlled(c,allowDriverPed)
    return c.state=="ready" and owned(c,c.handle,allowDriverPed)
end
local function start_load()
    run.entry = run.entry + 1
    run.started = run.now
    run.settled = nil
    run.ready, run.failed = 0, 0
    run.last_progress_sig, run.last_progress_log = "", -1
    set_hud(nil, nil)
    if #order == 0 then
        run.phase = "settled"
        finish_load()
        return
    end
    run.phase = "preparing"
    run.away_hidden = false
    run.cursor,run.spawn,run.reuse=1,0,0
end
local function prepare_batch()
    local to_spawn, reuse = run.spawn,run.reuse
    for i=run.cursor,math.min(run.cursor+2,#order) do
        local id=order[i]
        run.cursor=i+1
        local c = cars[id]
        if c ~= nil then
            c.errs = {}; c.tries = 0; c.job = nil; c.adopted = nil; c.handle = nil; c.settle_t = nil
            c.verify_at = 0; c.refitted = nil
            local def = c.def
            -- 1) 槽里是否已有车？（上一轮隐藏复用 / 热重载遗留；不重复生成）
            local existing = near30(def.x, def.y, FLOOR + 0.8, G30.CFG.any_radius, 0)
            local q=claims[c.rec.rid]
            if q or existing then
                if q and (not existing or existing==q.h) and owned(c,q.h) then
                    c.handle=q.h
                    c.state="verify"
                    reuse+=1
                else
                    c.state="queued"
                    mark_failed(c,"unknown_or_moved_vehicle")
                end
            else
                -- 2) 空槽：按记录 fit.rest（或模型尺寸 fallback）决定生成高度；绝不用统一车高
                local minz = dims_minz(c.rec.model)
                local fp = Slots.fit_plan(c.rec, minz)
                c.minz = minz
                c.fit = fp
                if fp.mode == "reject" then
                    c.state = "queued"
                    mark_failed(c, "fit_reject:" .. tostring(fp.reason))
                else
                    c.rest = fp.rest
                    c.needs_settle = (fp.mode == "settle")
                    local opts = {
                        place_on_ground = false, freeze = true,
                        locate_radius = G30.CFG.spawn_radius, delete_on_fail = false,
                        queue = true, timeout = 35.0,
                    }
                    local okj, job = pcall(V.spawn, c.exp, def.x, def.y, FLOOR + fp.rest, def.hd, opts)
                    if okj and type(job) == "table" then
                        c.job = job
                        c.state = "queued"
                        to_spawn = to_spawn + 1
                    else
                        c.state = "queued"
                        mark_failed(c, "spawn_call:" .. tostring(job))
                    end
                end
            end
        end
    end
    run.spawn,run.reuse=to_spawn,reuse
    if run.cursor<=#order then return end
    run.phase="loading"
    log30(string.format("LOAD entry=%d occupied=%d spawn=%d reuse=%d blocked=%d failed0=%d",
        run.entry, run.occupied, to_spawn, reuse, run.blocked, run.failed))
    if run.ready + run.failed >= run.occupied then finish_load() end
end

-- ---------------------------------------------------------------------------
-- 自动校准（仅在 fit_plan 判 settle 时）：解冻 -> 落定 -> 冻结 -> 量 rest / 血量 / low -> 回写 fit
-- ---------------------------------------------------------------------------
local function begin_settle(c)
    local h = c.handle
    c.state = "settling"
    c.settle_t = 0
    c.settle_still = 0
    local _, _, z = pos30(h)
    c.settle_prev_z = z
    N30("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, false)
    N30("VEHICLE::SET_DISABLE_SUPERDUMMY", "h,b->", h, true)
    N30("PHYSICS::ACTIVATE_PHYSICS", "h->", h)
    log30(string.format("SETTLE BEGIN slot=%s rest0=%.3f low=%.3f -> unfreeze", c.id, c.rest or -1, c.fit and c.fit.low or 0))
end

local function step_settle(c, dt)
    local h = c.handle
    if not owned(c,h) then mark_failed(c, "settle:lost"); return end
    local x, y, z = pos30(h)
    c.settle_t = c.settle_t + dt
    local dz = math.abs((z or 0) - (c.settle_prev_z or z or 0))
    if c.settle_t >= G30.CFG.settle_grace and dz < G30.CFG.settle_eps then
        c.settle_still = (c.settle_still or 0) + dt
    else
        c.settle_still = 0
    end
    c.settle_prev_z = z
    if not ((c.settle_still >= G30.CFG.settle_stable and speed30(h) < 0.05) or c.settle_t >= Slots.TOL.max_settle_seconds) then
        return
    end
    -- 收尾：先冻结，再量
    N30("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
    local _, _, z2 = pos30(h)
    local rest, rest_or_err = Slots.fit_after_settle(z2, body30(h), c.minz, c.exp.condition.body_health)
    if not rest then mark_failed(c, "settle:" .. tostring(rest_or_err)); return end
    c.rest = rest
    -- 重新贴到精确车位（x,y 用槽位中心、z=floor+测得 rest、朝向槽位 yaw），保持冻结
    place30(h, c.def, FLOOR + rest)
    -- Verify with the measured height in memory. Only persist after a complete match.
    local measured=Slots.copy(c.rec)
    measured.fit={rest=rest,src="auto"}
    measured.chk=Slots.record_chk(measured)
    c.measured=measured
    log30(string.format("SETTLE DONE slot=%s rest=%.3f low=%s t=%.2f", c.id, rest,
        c.minz and string.format("%.3f", rest + c.minz) or "n/a", c.settle_t))
    c.state = "verify"; c.tries = 0; c.verify_at = 0
end

-- ---------------------------------------------------------------------------
-- 就绪校验：每 tick 预算 1 辆；不通过重试 2 次；仍失败 -> failed（记录保留，不覆盖、不盲删）
-- ---------------------------------------------------------------------------
local function verify_car(c, now)
    local h = c.handle
    if not owned(c,h) then mark_failed(c, "verify:lost"); return end
    local x, y, z = pos30(h)
    -- V2.4.2: after the tyre-height fix some spawned cars (observed R10 kamacho) fall back to
    -- their old settled z during V.spawn's job. Re-seat such a trust car once at its raised
    -- target and freeze, then verify on a later tick. settle cars already got place30().
    if not c.measured and c.rest and z and not c.refitted then
        local wantz = FLOOR + c.rest
        if z < wantz - 0.004 then
            c.refitted = true
            place30(h, c.def, wantz)
            log30(string.format("REFIT slot=%s z %.3f->%.3f rest=%.3f", c.id, z, wantz, c.rest))
            c.verify_at = now + 0.12
            return
        end
    end
    local hd = heading30(h)
    local bh = body30(h)
    local errs = nil
    if G30.CFG.capture_verify then
        local okc, snap = pcall(V.capture, h)
        if not okc or type(snap) ~= "table" then
            errs = { "capture:" .. tostring(snap) }
        else
            local okv, e = Slots.verify(c.measured or c.rec, snap, { x = x, y = y, z = z, heading = hd, body_health = bh, minz = c.minz }, { slot = c.def })
            errs = e
        end
    else
        local okv, e = Slots.verify(c.rec, {
            model = { hash = c.rec.model },
            mods = { ok = true, installed = c.exp.mods.installed },
            paint = c.exp.paint, condition = c.exp.condition, lights = c.exp.lights, plate = c.exp.plate,
        }, { x = x, y = y, z = z, heading = hd, body_health = bh, minz = c.minz }, { slot = c.def })
        errs = e
    end
    if errs == nil or #errs == 0 then
        if Slots.last_soft then log30("VERIFY SOFT slot=" .. c.id .. " " .. table.concat(Slots.last_soft, " | ")) end
        if c.measured then
            local ok,err=Slots.update_fit(ctx,c.id,c.rec.rid,c.rest,"auto")
            if not ok then mark_failed(c,"fit_write:"..tostring(err));return end
            c.rec=ctx.records[c.id]
            c.exp=Slots.expand(c.rec,c.id)
            c.measured=nil
        end
        c.state = "ready"
        run.ready = run.ready + 1
        apply_show(h, run.inside)
        N30("VEHICLE::SET_VEHICLE_DOORS_LOCKED","h,i32->",h,1)
        log30(string.format("CAR READY slot=%s rid=%s mods=%d pos=%.3f,%.3f,%.3f rest=%s t=%.2f",
            c.id, c.rec.rid, #c.exp.mods.installed, x or 0, y or 0, z or 0,
            c.rec.fit and string.format("%.3f", c.rec.fit.rest) or "n/a", (run.started and (run.now - run.started)) or 0))
        progress_log(false)
        return
    end
    c.tries = (c.tries or 0) + 1
    c.errs = errs
    if c.tries > G30.CFG.verify_retries then
        mark_failed(c, "verify:" .. table.concat(errs, " | "):sub(1, 280))
    else
        c.state = "verify"
        c.verify_at = now + G30.CFG.verify_retry_gap
        log30(string.format("VERIFY RETRY slot=%s try=%d errs=%s", c.id, c.tries, table.concat(errs, " | "):sub(1, 200)))
    end
end

-- ---------------------------------------------------------------------------
-- 每 tick 推进：jobs -> settle -> verify -> finish；outside 时完成的车立刻隐藏
-- ---------------------------------------------------------------------------
  local function advance(dt)
      local okv, errv = pcall(V.update, dt)
      if not okv then log30("V.update error " .. tostring(errv)) end
      local now = run.now

    -- 1) job 完成
      for _, id in ipairs(order) do
          local c = cars[id]
          if (c.state == "queued" or c.state == "restoring") and c.job ~= nil then
              local j = c.job
            if j.handle ~= nil and j.done ~= true then c.state = "restoring" end
            if j.done == true then
                if j.ok == true and j.handle ~= nil and live30(j.handle) then
                    if not safe_entity(c,j.handle) then mark_failed(c,"unsafe_spawn");continue end
                    claims[c.rec.rid]={id=c.id,h=j.handle}
                    c.handle = j.handle
                    if c.needs_settle then
                        begin_settle(c)
                    else
                        c.state = "verify"; c.tries = 0; c.verify_at = 0
                    end
                else
                    c.state = "restoring"
                    mark_failed(c, string.format("spawn:%s:%s", tostring(j.error_code), tostring(j.error or "")))
                end
            end
        end
    end

    -- 2) settle
    for _, id in ipairs(order) do
        local c = cars[id]
        if c.state == "settling" then step_settle(c, dt) end
    end

    -- 3) verify（预算）
    local budget = G30.CFG.verify_budget
    for _, id in ipairs(order) do
        if budget <= 0 then break end
        local c = cars[id]
        if c.state == "verify" and now >= (c.verify_at or 0) then
            budget = budget - 1
            verify_car(c, now)
        end
    end

    -- 4) 全终态？
    if run.phase == "loading" and (run.ready + run.failed) >= run.occupied then
        finish_load()
    else
        progress_log(false)
    end
end

local function hide_all()
    local n = 0
    for _, id in ipairs(order) do
        local c = cars[id]
        if controlled(c) then
            apply_show(c.handle, false)
            n = n + 1
        end
    end
    if n > 0 then log30(string.format("HIDE n=%d alive=true (freeze+invisible+collision off; reuse, not unloaded)", n)) end
    set_hud(nil, nil)
end

-- Inputs are scoped to claimed Gallery vehicles. Never adopt traffic or vanilla cars.
local play={state="idle",since=0}
local function dist2(x,y,a,b) return (x-a)^2+(y-b)^2 end
local dispatchStatus="idle"
local function state(s)
    if s=="out" or s=="undo" then endFilm("cancel") end
    if s=="out" then dispatchStatus="outside" end
    if s=="idle" then play.remote=nil;dispatchStatus="idle" end
    play.state=s
    play.dwellStart=nil
    play.marker=nil
    play.since=run.now
    log30("PLAY "..s.." "..(play.c and play.c.id or "-").." parked="..run.occupied)
end
local function notice(s)
    play.note=s
    play.untilTime=run.now+3
    log30("PLAY "..s)
    -- VISE 0.9.8's ImGui on_hud does not render under the VODKA frame-generation
    -- safe mode (DX12 Present is not patched), so use the game's native UI bridge
    -- for player-visible prompts/feedback. The phone page remains the primary UI.
    if type(vise.gameui)=="table" and type(vise.gameui.notice)=="function" then
        pcall(vise.gameui.notice,"tip","GALLERY 30",tostring(s),nil,2.8)
    end
end
local function gameTip(text, secs)
    if type(vise.gameui)=="table" and type(vise.gameui.notice)=="function" then
        pcall(vise.gameui.notice,"tip","GALLERY 30",tostring(text),nil,secs or 2.6)
    end
end
local function using(p)
    local h=N30("PED::GET_VEHICLE_PED_IS_USING","h,b->h",p,false)
    if live30(h) then return h end
end
local function seat(h,i)
    local p=N30("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",h,i)
    if live30(p) then return p end
end
local function solo(h,p)
    if seat(h,-1)~=p then return false end
    for i=0,6 do if seat(h,i) then return false end end
    return true
end
local function walkHome(p)
    N30("STREAMING::REQUEST_COLLISION_AT_COORD","v3->",3250,-1599,29.5)
    N30("ENTITY::SET_ENTITY_COORDS_NO_OFFSET","h,v3,b,b,b,f32->",p,3250,-1599,29.5,false,false,false,0)
    N30("ENTITY::SET_ENTITY_HEADING","h,f32->",p,0)
end
local function clearDrop(ax, ay, az)
    ax, ay, az = ax or dx, ay or dy, az or gz
    if near30(ax,ay,az,5,0) then return false end
    local buf=buffer.create(16)
    return not N30("PED::GET_CLOSEST_PED","v3,f32,b,b,buf,b,b,b,b->b",ax,ay,az,2.5,true,true,buf,false,false,false,false)
end

-- ============================================================================
-- V2.4 首次存车（外部可接管车辆，停在城市入口）
-- 事务顺序：确认空位 -> 完整读取 & 生成记录 -> 写 g30:deposit 并回读 -> 把
-- 原车（同一个实体，不另造克隆）在遮挡中移入空位 -> trust/settle -> verify
-- -> commit_park 回读 -> 清理 deposit。任何一步失败都把原车放回入口并重新
-- 入座（控制权恢复），保留 retry 事务记录；绝不删除唯一原车。
-- ============================================================================
local dep = nil
local function loan_outstanding()
    return Slots.store.get(loanKey) ~= nil or Slots.store.get(legacyLoanKey) ~= nil
end
local function free_slot()
    for _, id in ipairs(Slots.ORDER) do
        if ctx.records[id] == nil and cars[id] == nil and Slots.store.get(Slots.slot_key(id)) == nil then
            return id
        end
    end
    return nil
end
local function sorted_order()
    local out = {}
    for _, id in ipairs(Slots.ORDER) do if cars[id] then out[#out + 1] = id end end
    return out
end
local function sanitized_capture(h)
    local saved = V.capture(h)
    if not saved or not saved.condition or not saved.lights or not saved.lights.groups then
        return nil, "incomplete snapshot"
    end
    saved.condition.engine_running = false
    for _, g in ipairs(saved.lights.groups) do
        if g.name == "headlights" or g.name == "brake" or g.name == "indicator_left" or g.name == "indicator_right" then
            g.on = false; g.flag = false
        end
    end
    return saved
end

local function deposit_notice(s) notice(s) end

local function deposit_restore_original(d, p, reason)
    local h = d.h
    local o = d.origin or {}
    if live30(h) then
        N30("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
        N30("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, true)
        N30("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", h, true, true, false)
        N30("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", h, false, true, false)
        N30("VEHICLE::SET_VEHICLE_DOORS_SHUT", "h,b->", h, true)
        place30(h, { x = o.x, y = o.y, hd = o.hd or gh }, o.z or gz)
        N30("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, false)
        N30("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", h, 0, 0, 0)
        if live30(p) and not using(p) then
            pcall(N30, "PED::SET_PED_INTO_VEHICLE", "h,h,i32->", p, h, -1)
        end
    end
    if d.dep ~= nil then
        d.dep.stage = "retry"
        d.dep.error = tostring(reason or "")
        d.dep.t = Slots.now()
        pcall(Slots.store.set, depositKey, d.dep)
    end
    dep = nil
    log30(string.format("DEPOSIT FAILED slot=%s restored=1 reason=%s", tostring(d.slot), tostring(reason)))
    notice("存车失败，原车已恢复 · 可重试")
end

local function deposit_commit(d, p)
    local def = Slots.BY_ID[d.slot]
    local ok, err = Slots.commit_park(ctx, d.slot, d.rec, { now = Slots.now() })
    if not ok then deposit_restore_original(d, p, "commit:" .. tostring(err)); return end
    local disk = Slots.store.get(Slots.slot_key(d.slot))
    if not Slots.same_record(disk, d.rec) then
        deposit_restore_original(d, p, "readback_mismatch"); return
    end
    local exp, eerr = Slots.expand(ctx.records[d.slot], d.slot)
    if exp == nil then deposit_restore_original(d, p, "expand:" .. tostring(eerr)); return end
    local c = { id = d.slot, def = def, rec = ctx.records[d.slot], exp = exp, state = "ready", errs = {},
                handle = d.h, rest = d.rec.fit and d.rec.fit.rest, minz = d.minz }
    claims[c.rec.rid] = { id = c.id, h = c.handle }
    cars[c.id] = c
    order = sorted_order()
    run.occupied, run.ready = #order, #order
    run.inside, run.phase = false, "away"
    apply_show(d.h, false)
    local removed = Slots.store.remove(depositKey)
    if not removed and Slots.store.get(depositKey) ~= nil then
        recovery_fail("deposit_clear_failed", "slot=" .. d.slot, { slot = d.slot, rid = c.rec.rid })
        return
    end
    dep = nil
    dispatchStatus = "idle"
    log30(string.format("DEPOSIT OK slot=%s rid=%s mods=%d rest=%s pieces=%d", d.slot, c.rec.rid, #exp.mods.installed,
        c.rec.fit and string.format("%.3f", c.rec.fit.rest) or "n/a", #exp.mods.installed))
    notice("已存入 " .. d.slot .. " · 回馆后可见")
end

local Club={price=1888888,key="g30:contract250",due=0,active=false,untilAt=0}
function Club.day()
    local function read(k) return N30("CLOCK::GET_CLOCK_"..k,"->i32") end
    local y,m,d=read("YEAR"),read("MONTH")+1,read("DAY_OF_MONTH")
    if y<1 or m<1 or m>12 or d<1 or d>31 then return end
    if m<=2 then y-=1;m+=12 end
    return 365*y+math.floor(y/4)-math.floor(y/100)+math.floor(y/400)+math.floor((153*(m-3)+2)/5)+d-1
end

function Club.total(n) return math.floor(Club.price*n/12) end
function Club.save(c)
    if not Slots.store.set(Club.key,c) then return false end
    local r=Slots.store.get(Club.key)
    if type(r)~="table" or r.paid~=c.paid or r.start~=c.start or r.pending~=c.pending or r.late~=c.late then return false end
    Club.c=r
    return true
end
function Club.status()
    local c=Club.c
    if Club.error or (c and c.pending) then return "review" end
    if not c then return "sale" end
    if c.late then return "late" end
    return "owner"
end
function Club.open() return Club.status()=="owner" end
function Club.pay(plan)
    if Club.busy or Club.error then return "review" end
    local c=Club.c
    if not Club.today or (c and c.pending) then return "review" end
    if plan=="finance" then
        if c then return "busy" end
        return Club.save({start=Club.today,paid=0,late=false}) and "ok" or "review"
    end
    if plan=="buy" then
        if c then return "busy" end
    elseif plan~="repay" or not c or c.paid>=12 or Club.today<c.start+7*(c.paid+1) then return "busy" end
    local nextN=if c then c.paid+1 else 12
    local cost=Club.total(nextN)-Club.total(c and c.paid or 0)
    Club.busy=true
    local pre={paid=c and c.paid or 0,start=c and c.start or Club.today,pending=cost,late=true}
    if not Club.save(pre) then Club.busy=false;Club.error=true;return "review" end
    local ok,took=pcall(N30,"VISE::_BANK_DEBIT","i64->i64",cost)
    local result="review"
    if ok and took==cost then
        local late=nextN<12 and Club.today>=pre.start+7*(nextN+1)
        if Club.save({paid=nextN,start=pre.start,late=late}) then result="ok" end
    elseif ok and took==0 then
        if c then
            if Club.save({paid=c.paid,start=c.start,late=true}) then result="funds" end
        else
            Slots.store.remove(Club.key)
            if Slots.store.get(Club.key)==nil then Club.c=nil;result="funds" end
        end
    end
    Club.busy=false
    if result=="review" then Club.error=true end
    log30("BILL "..plan.." "..result.." due="..cost)
    return result
end
function Club.tick(inside)
    if not Club.init then
        Club.init=true
        Club.c=Slots.store.get(Club.key)
        local c=Club.c
        if c~=nil and (type(c)~="table" or not is_finite(c.start) or not is_finite(c.paid) or c.paid<0 or c.paid>12 or c.paid%1~=0 or type(c.late)~="boolean") then Club.c=nil;Club.error=true end
        Club.untilAt=tonumber(Slots.store.get("g30:nextCall")) or 0
    end
    if run.now<(Club.poll or 0) then return end
    Club.poll=run.now+1
    local ok,day=pcall(Club.day)
    if not ok or not day then return end
    if not Club.today then log30("CLUB day="..day.." status="..Club.status()) end
    Club.today=day
    local c=Club.c
    if c and not c.late and not c.pending then
        for i=1,12 do
            if Club.c.paid>=12 or day<Club.c.start+7*(Club.c.paid+1) then break end
            if Club.pay("repay")~="ok" then break end
        end
    end
end
function Club.repair(h)
    local function apply(k,sig,...)
        local ok,err=pcall(N30,"VEHICLE::"..k,sig,h,...)
        if not ok then log30("SERVICE failed "..k.." "..tostring(err)) end
    end
    for _,k in ipairs({"BODY","ENGINE","PETROL_TANK"}) do
        apply("SET_VEHICLE_"..k.."_HEALTH","h,f32->",1.0)
    end
    apply("SET_VEHICLE_DIRT_LEVEL","h,f32->",0)
    apply("_SET_INTERIOR_DIRT_LEVEL","h,f32->",0)
    apply("_SET_MUD_LEVEL_FOR_VEHICLE","h,f32->",0)
    local snap=V.capture(h)
    local cond=snap and snap.condition
    for _,i in ipairs(cond and cond.tyres_burst or {}) do
        if type(i)=="number" and i>=0 and i<=7 and i%1==0 then apply("SET_VEHICLE_TYRE_FIXED","h,i32->",i) end
    end
end
function Club.heal(s)
    if not s or not s.condition then return end
    local c=s.condition
    c.body_health=1;c.engine_health=1;c.petrol_tank_health=1
    c.dirt=0;c.interior_dirt=0;c.mud=0;c.tyres_burst={}
end
function Club.left() return math.max(0,Club.untilAt-Slots.now()) end
function Club.mark()
    Club.untilAt=Slots.now()+60
    if not Slots.store.set("g30:nextCall",Club.untilAt) then log30("WARN cooldown not persisted") end
end
function Club.info()
    local c=Club.c
    local paid=c and c.paid or 0
    return {status=Club.status(),paid=paid,amount=Club.total(math.min(12,paid+1))-Club.total(paid),
        days=c and math.max(0,c.start+7*(paid+1)-(Club.today or c.start)) or 7}
end


local function begin_deposit_tx(d, p)
    if not Club.open() or not d.independent then
        notice("请在喷漆室选择登记至展览馆");dep=nil;return
    end
    local h = d.h
    local ox, oy, oz = pos30(h)
    local oh = heading30(h)
    if not (ox and oy and oz) then deposit_notice("存车失败：读不到车辆位置"); dep = nil; return end
    local saved, why = sanitized_capture(h)
    if not saved then
        log30("DEPOSIT REJECT capture: " .. tostring(why))
        notice("存车失败：车辆读取不完整，原车保留"); dep = nil; return
    end
    local rec, err = Slots.record_from_capture(saved, { slot = d.slot, rid = Slots.new_rid("rec"), src = "park", now = Slots.now() })
    if not rec then
        log30("DEPOSIT REJECT record: " .. tostring(err))
        notice("存车失败：无法生成完整记录，原车保留"); dep = nil; return
    end
    if not same_model(model30(h), rec.model) then
        notice("存车失败：车辆身份变化，原车保留"); dep = nil; return
    end
    local minz = dims_minz(rec.model)
    local fp = Slots.fit_plan(rec, minz)
    if fp.mode == "reject" then
        log30("DEPOSIT REJECT fit: " .. tostring(fp.reason))
        notice("存车失败：车高/落地校验不可用，原车保留"); dep = nil; return
    end
    local nr = V242.fit_target_rest(minz)
    if nr ~= nil then
        rec.fit = { rest = nr, src = "park" }
        fp = { mode = "trust", rest = nr, low = -0.002, drop = 0 }
    else
        rec.fit = { rest = fp.rest, src = "park" }
    end
    rec.chk = Slots.record_chk(rec)
    local okv, verr = Slots.validate_record(rec)
    if not okv then notice("存车失败：记录校验不通过，原车保留"); log30("DEPOSIT REJECT validate: " .. tostring(verr)); dep = nil; return end
    local exp=Slots.expand(rec,d.slot)
    if not exp or loan_outstanding() or not ctx.writable or ctx.tx or free_slot()~=d.slot or using(p)~=h or not solo(h,p) then
        notice("登记条件变化，请重试");return
    end
    local loan={v=1,id=d.slot,rid=rec.rid,rec=rec,t=Slots.now(),last={x=ox,y=oy,z=oz}}
    if not Slots.store.set(loanKey,loan) then notice("展馆登记写入失败");return end
    local back=Slots.store.get(loanKey)
    if type(back)~="table" or back.v~=1 or back.id~=d.slot or back.rid~=rec.rid or not Slots.same_record(rec,back.rec) then
        recovery_fail("registration_readback",d.slot,{slot=d.slot})
        notice("登记记录待核对，原车保留");return
    end
    local c={id=d.slot,def=Slots.BY_ID[d.slot],rec=rec,exp=exp,state="ready",errs={},handle=h,rest=rec.fit.rest,minz=minz}
    claims[rec.rid]={h=h,id=d.slot}
    play.c=c
    play.remote=nil
    state("out")
    log30("VIP registered outside "..c.id.." rid="..rec.rid)
    gameTip("已登记至展览馆 · "..c.id.." 已预留，您可继续驾驶",4)
end


-- Separate preview from authorization. A failed native speed read is never stationary.
local function parkingGate(full, speed, now, since)
    if full then return "full", nil end
    if type(speed)~="number" or not (speed>=0 and speed<=1.0) then return "slow", nil end
    if speed>0.35 then return "preview", nil end
    since=since or now
    return (now-since>=0.35 and "ready" or "preview"), since
end
local function depositTick(p, px, py, pz, inside)
    if not dep then return false end
    local d = dep
    local h = d.h
    local t = run.now - (d.since or run.now)
    local hintTop = "GALLERY 30  ·  存入车辆"
    if d.phase == "confirm" then
        local v = using(p)
        if not live30(h) or v ~= h or not solo(h, p) or inside or dist2(px, py, gx, gy) > 8^2 or math.abs(pz - gz) > 3 then
            dep = nil; notice("存车已取消：车辆或位置改变"); log30("DEPOSIT cancel changed")
            return true
        end
        if free_slot() ~= d.slot then
            dep = nil; notice("存车已取消：空位已变化"); log30("DEPOSIT cancel slot changed")
            return true
        end
        local vx,vy,vz=pos30(h)
        if not vx or not vy or not vz or dist2(vx,vy,gx,gy)>8^2 or math.abs(vz-gz)>3
            or ctx.tx or not ctx.writable or loan_outstanding() or pending or run.recovery or run.error or film.name or run.phase~="away" then
            dep=nil;notice("存车已取消 · 请检查位置和车库状态");return true
        end
        local gate,since=parkingGate(false,N30("ENTITY::GET_ENTITY_SPEED","h->f32",h),run.now,d.still)
        d.still=since
        if gate=="slow" then dep=nil; notice("存车已取消 · 请减速停稳"); return true end
        local msg=gate=="ready" and ("拟存入 "..d.slot.." · [Y] 确认  [N] 取消") or ("拟存入 "..d.slot.." · 请刹车停稳  [N] 取消")
        set_hud(hintTop,msg)
        if d.lastGate~=gate or not d.tipAt or run.now-d.tipAt>2.2 then
            d.tipAt=run.now; d.lastGate=gate; gameTip(msg,2.3)
        end
        if vise.input.just_pressed("N") or vise.input.just_pressed("BACKSPACE") then
            dep = nil; log30("DEPOSIT cancel slot=" .. d.slot); notice("已取消存车，原车保留")
            return true
        end
        if vise.input.just_pressed("Y") or vise.input.just_pressed("ENTER") then
            if gate=="ready" then begin_deposit_tx(d, p) else log30("DEPOSIT wait still") end
        end
        return true
    end
    if d.phase == "eject" then
        set_hud(hintTop, "正在存入 " .. d.slot .. " · 请稍候")
        if not d.tipAt or run.now - d.tipAt > 2.2 then d.tipAt = run.now; gameTip("正在存入 " .. d.slot .. " · 请稍候", 2.4) end
        if using(p) == h then
            pcall(N30, "PED::_WARP_PED_OUT_OF_VEHICLE", "h->", p)
            return true
        end
        if using(p) ~= nil and using(p) ~= h then
            deposit_restore_original(d, p, "player changed vehicle"); return true
        end
        if not live30(h) or using(p) == h then return true end
        if t > 6 then deposit_restore_original(d, p, "eject timeout"); return true end
        local def = Slots.BY_ID[d.slot]
        N30("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", h, false, true, false)
        N30("VEHICLE::SET_VEHICLE_DOORS_SHUT", "h,b->", h, true)
        N30("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false)
        N30("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", h, false, false, false)
        place30(h, def, FLOOR + d.fp.rest)
        Club.repair(h)
        N30("STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", def.x, def.y, FLOOR + 0.8)
        d.prev_z = select(3, pos30(h))
        d.since = run.now
        if d.fp.mode == "settle" then
            N30("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, false)
            N30("VEHICLE::SET_DISABLE_SUPERDUMMY", "h,b->", h, true)
            N30("PHYSICS::ACTIVATE_PHYSICS", "h->", h)
            d.phase = "settle"
        else
            d.phase = "verify"
            d.vt = run.now
        end
        return true
    end
    if d.phase == "settle" then
        set_hud(hintTop, "正在落定 " .. d.slot .. " · 请稍候")
        if not d.tipAt or run.now - d.tipAt > 2.2 then d.tipAt = run.now; gameTip("正在落定 " .. d.slot .. " · 请稍候", 2.4) end
        local _, _, z = pos30(h)
        d.settle_elapsed = (d.settle_elapsed or 0) + math.max(0, 0.016)
        local dz = math.abs((z or 0) - (d.prev_z or z or 0))
        if d.settle_elapsed >= 0.25 and dz < 0.004 then d.still = (d.still or 0) + 0.016 else d.still = 0 end
        d.prev_z = z
        if not ((d.still >= 0.25) or t >= 1.6) then return true end
        N30("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
        local _, _, z2 = pos30(h)
        local rest, rerr = Slots.fit_after_settle(z2, body30(h), d.minz, d.rec.cond.bh)
        if not rest then deposit_restore_original(d, p, "settle:" .. tostring(rerr)); return true end
        d.rec.fit = { rest = rest, src = "park" }
        d.rec.t = Slots.now()
        d.rec.chk = Slots.record_chk(d.rec)
        d.dep.rec = d.rec
        pcall(Slots.store.set, depositKey, d.dep)
        place30(h, Slots.BY_ID[d.slot], FLOOR + rest)
        d.phase = "verify"; d.vt = run.now; d.since = run.now
        log30(string.format("DEPOSIT settle slot=%s rest=%.3f", d.slot, rest))
        return true
    end
    if d.phase == "verify" then
        set_hud(hintTop, "正在校验 " .. d.slot .. " · 请稍候")
        if not d.tipAt or run.now - d.tipAt > 2.2 then d.tipAt = run.now; gameTip("正在校验 " .. d.slot .. " · 请稍候", 2.4) end
        if t > 3.0 then deposit_restore_original(d, p, "verify timeout"); return true end
        if run.now - (d.vt or 0) < 0.12 then return true end
        d.vt = run.now
        local def = Slots.BY_ID[d.slot]
        local x, y, z = pos30(h)
        local hd = heading30(h)
        if not live30(h) or not same_model(model30(h), d.rec.model) then deposit_restore_original(d, p, "lost entity"); return true end
        local snap = V.capture(h)
        local vok, verrs = Slots.verify(d.rec, snap, { x = x, y = y, z = z, heading = hd, body_health = body30(h), minz = d.minz }, { slot = def })
        if vok then
            deposit_commit(d, p)
        elseif t > 2.4 then
            deposit_restore_original(d, p, "verify:" .. table.concat(verrs or {}, "|"):sub(1, 160))
        end
        return true
    end
    return true
end

recoverDeposit = function()
    local raw = Slots.store.get(depositKey)
    if raw == nil then return true end
    if type(raw) ~= "table" or raw.v ~= 1 or type(raw.slot) ~= "string" or not BY_ID[raw.slot] then
        return recovery_fail("deposit_invalid", "shape/slot", {})
    end
    local ok, why = Slots.validate_record(raw.rec or {})
    if not ok or raw.rec.st ~= "parked" then return recovery_fail("deposit_invalid", "record:" .. tostring(why), { slot = raw.slot }) end
    local slot = raw.slot
    local skey = Slots.slot_key(slot)
    local disk = Slots.store.get(skey)
    if disk ~= nil then
        if type(disk) == "table" and disk.st == "parked" and disk.rid == raw.rec.rid then
            if Slots.store.remove(depositKey) then
                log30("DEPOSIT RECOVERED slot=" .. slot .. " (already committed)")
                return true
            end
            return recovery_fail("deposit_clear_failed", slot, { slot = slot })
        end
        return recovery_fail("slot_occupied", "deposit slot=" .. slot .. " has other rid=" .. tostring(type(disk) == "table" and disk.rid or "?"), { slot = slot })
    end
    local hit = find_same_outside(raw.rec.model, raw.origin)
    if hit then
        -- Original entity is still outside (crash before it was moved / committed). The prepared
        -- record was never committed, so drop only the pending copy; keep the original car untouched.
        if Slots.store.remove(depositKey) then
            log30("DEPOSIT aborted: original outside slot=" .. slot .. " where=" .. tostring(hit.where))
            return true
        end
        return recovery_fail("deposit_abort_failed", slot, { slot = slot })
    end
    local okc, err = Slots.commit_park(ctx, slot, raw.rec, { now = Slots.now() })
    if not okc then return recovery_fail("deposit_restore_failed", tostring(err), { slot = slot }) end
    if not Slots.same_record(Slots.store.get(skey), raw.rec) then return recovery_fail("deposit_readback_mismatch", slot, { slot = slot }) end
    if Slots.store.remove(depositKey) then
        log30("DEPOSIT RECOVERED slot=" .. slot .. " rid=" .. raw.rec.rid .. " (no outside entity; committed)")
    else
        log30("WARN deposit key clear failed after commit slot=" .. slot)
    end
    return true
end

local function beginDrive(c,p)
    if not Club.open() then notice("展馆服务暂停");return end
    local vv=using(p)
    local allowPed=(vv==c.handle and solo(c.handle,p)) and p or nil
    if not controlled(c,allowPed) or not c.rec.fit or not ctx.writable or ctx.tx or vise.storage.get(loanKey) then
        notice("Vehicle unavailable") return
    end
    if not Slots.same_record(c.rec,vise.storage.get(Slots.slot_key(c.id))) then notice("Record changed") return end
    local snap=allowPed and sanitized_capture(c.handle) or V.capture(c.handle)
    local valid,errs=Slots.verify(c.rec,snap,nil,{slot=c.def,seated=allowPed~=nil})
    if not valid then
        log30("TAKE rejected "..c.id.." "..table.concat(errs or {},","))
        notice("Vehicle changed") return
    end
    play.retry=false
    play.c=c
    state("request")
    N30("STREAMING::REQUEST_COLLISION_AT_COORD","v3->",dx,dy,gz)
end
local function backToBay(c,h)
    N30("VEHICLE::SET_VEHICLE_ENGINE_ON","h,b,b,b->",h,false,true,false)
    N30("VEHICLE::SET_VEHICLE_DOORS_SHUT","h,b->",h,true)
    apply_show(h,false)
    place30(h,c.def,FLOOR+c.rec.fit.rest)
    if c.rec.cond.dirt==0 and c.rec.cond.idirt==0 and c.rec.cond.mud==0 and c.rec.cond.burst=='' then Club.repair(h) end
    -- V2.4: delivery placement/drop can slightly damage the car (observed emerus
    -- body_health 1 -> 0.94667) while the slot record still says 1. Returning the
    -- un-driven car to its bay must restore the recorded condition, otherwise the
    -- next phone request is rejected as "changed" by Slots.verify.
    if type(c.rec.cond)=="table" then
        if is_finite(c.rec.cond.bh) then pcall(N30,"VEHICLE::SET_VEHICLE_BODY_HEALTH","h,f32->",h,c.rec.cond.bh) end
        if is_finite(c.rec.cond.eh) then pcall(N30,"VEHICLE::SET_VEHICLE_ENGINE_HEALTH","h,f32->",h,c.rec.cond.eh) end
        if is_finite(c.rec.cond.ph) then pcall(N30,"VEHICLE::SET_VEHICLE_PETROL_TANK_HEALTH","h,f32->",h,c.rec.cond.ph) end
    end
end
local function resetPlay()
    play.c=nil
    play.drop=nil
    state("idle")
end
local function duringCut(p,inside)
    if not film.name then return false end
    if play.state=="idle" then
        if film.target then
            if not coveredNow() then
                if film.t>2.5 then endFilm("no_cover") end
                return true
            end
            local d=film.target
            if using(p) or inside==d.back then endFilm("cancel") return true end
            N30("STREAMING::REQUEST_COLLISION_AT_COORD","v3->",d.x,d.y,d.z)
            N30("ENTITY::SET_ENTITY_COORDS_NO_OFFSET","h,v3,b,b,b,f32->",p,d.x,d.y,d.z,false,false,false,0)
            N30("ENTITY::SET_ENTITY_HEADING","h,f32->",p,d.back and 0 or 5.9)
            film.target=nil
            log30("MASK221 walk transfer")
            return true
        end
        local back=film.name=="REVEAL"
        local dest=back and inside or not back and not inside
        if dest and not using(p) then
            local x,y,z=pos30(p)
            N30("STREAMING::REQUEST_COLLISION_AT_COORD","v3->",x,y,z)
            local ready=streamed(p) and not N30("ENTITY::IS_ENTITY_IN_AIR","h->b",p)
                and (not back or (run.phase=="settled" and run.ready==run.occupied and run.failed+run.blocked==0))
            if ready then
                film.good=film.good or film.t
                if film.t-film.good>.6 then holdPed(p);releaseFilm() end
            else film.good=nil end
        end
        return true
    end
    return false
end
local function departure(c,h,p,t,v,x,y,z)
    local dest=play.remote and play.drop or V242.GATE_DROP
    if t>20 or v~=h or not solo(h,p) or dist2(x,y,dest.x,dest.y)>4 or math.abs(z-dest.z)>2.4 then
        state("undo") return
    end
    N30("STREAMING::REQUEST_COLLISION_AT_COORD","v3->",dest.x,dest.y,dest.z)
    local engine=N30("VEHICLE::GET_IS_VEHICLE_ENGINE_RUNNING","h->b",h)
    if not engine then N30("VEHICLE::SET_VEHICLE_ENGINE_ON","h,b,b,b->",h,true,true,false) end
    if not streamed(h) or not engine then play.stable=nil return end
    if not play.grounded then
        play.grounded=N30("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY","h,b,i32,b->b",h,true,0,true)
        return
    end
    if speed30(h)>.15 or math.abs(z-(play.lastZ or z))>.02 then play.stable=nil end
    play.lastZ=z
    play.stable=play.stable or run.now
    if run.now-play.stable<.85 then return end
    releaseFilm()
    if film.name then return end
    N30("ENTITY::SET_ENTITY_VELOCITY","h,v3->",h,0,0,0)
    N30("ENTITY::FREEZE_ENTITY_POSITION","h,b->",h,false)
    play.x,play.y=x,y
    state("move")
end

-- Cross-script API only passes flat, validated summaries. All native calls run on controller tick.
local pending=nil

-- ============================================================================
-- V2.4.2 UX: roof prompt (~10 m), door prompt + 0.8 s hold, garage map blip,
--           called-car map blip. Uses VISE lib prompt_helpers/game_ui when available.
-- ============================================================================
local ux = { carId=nil, carPrompt=nil, doorId=nil, doorPrompt=nil, doorSide=nil, holdStart=nil,
             holdTipAt=0, callBlip=nil, callBlipEntity=nil, garageBlip=nil, garageTryAt=-1e9,
             doorIn = { x = 3250, y = -1601.5, z = 28.28, r2 = 4.2^2, side = "leave", back = false },
             doorOut = { x = gx, y = gy, z = gz - 0.55, r2 = 4.8^2, side = "enter", back = true } }
function ux.removeCarPrompt()
    if ux.carPrompt and PH and PH.remove then pcall(PH.remove, ux.carPrompt) end
    ux.carPrompt=nil; ux.carId=nil
end
function ux.removeDoorPrompt()
    if ux.doorPrompt and PH and PH.remove then pcall(PH.remove, ux.doorPrompt) end
    ux.doorPrompt=nil; ux.doorSide=nil; ux.holdStart=nil
end
function ux.removeCallBlip()
    if ux.callBlip and GUI and GUI.remove_blip then pcall(GUI.remove_blip, ux.callBlip) end
    ux.callBlip=nil; ux.callBlipEntity=nil
end
function ux.padHeld()
    return Club.pad("A") or Club.pad("CROSS")
end
function ux.hold(id,ready)
    local pressed=vise.input.is_down("E") and "keyboard" or (ux.padHeld() and "pad" or nil)
    if not pressed then ux.latch=false end
    local phone=vise.gameui and vise.gameui.phone
    if not ready or not pressed or ux.latch or (phone and phone.is_open()) then ux.press=nil;return 0 end
    local a=ux.press
    if a then a.tick=ux.tickId end
    if not a or a.id~=id or a.source~=pressed then
        ux.press={id=id,source=pressed,start=run.now,tick=ux.tickId}
        return 0
    end
    if run.now-a.start>=.8 then ux.latch=true;ux.press=nil;return 1 end
    return math.max(0,(run.now-a.start)/.8)
end
function ux.cabin(id,ready,label)
    local progress=ux.hold(id,ready)
    if ux.D and not ux.noDraw then
        local ok,err=pcall(function()
            ux.device()
            ux.paint({cabin=true,label=label},progress,nil,0)
        end)
        if not ok then ux.noDraw=true;log30("DOOR cabin draw "..tostring(err)) end
    end
    if not ux.D or ux.noDraw then
        if run.now>=(ux.cabinTip or 0) then
            gameTip(label.."   E / A / ×   "..math.floor(progress*100).."%",1)
            ux.cabinTip=run.now+.8
        end
    end
    return progress==1
end

function ux.sprite(key,path)
    if not GUI or not GUI.map or not GUI.map.sprite then return end
    if ux[key] then return ux[key] end
    local id,err=GUI.map.sprite("gallery250_"..key,{image=path,frame="none",fit="contain",rim=0})
    if not id then id,err=GUI.map.sprite("gallery250_"..key,{image=path,shape="square",fit="contain",rim=0}) end
    if not id then id,err=GUI.map.sprite("gallery250_"..key,{image=path}) end
    log30("MAP sprite "..key.." "..tostring(id or err))
    ux[key]=id
    return id
end
function ux.syncGarageBlip()
    if not GUI or ux.garageBlip or run.now-ux.garageTryAt<3 then return end
    ux.garageTryAt=run.now
    local sprite=ux.sprite("property","g30_shutter221/gallery.png")
    if sprite and GUI.map.style and not ux.propStyle then
        ux.propStyle=GUI.map.style("gallery251_property",{sprite=sprite,sprite_color=0xFFFFFF,frame_color=0xEBCB89,size=1})
    end
    local opts={coords={x=gx,y=gy,z=gz+.4},style=ux.propStyle,sprite=sprite,scale=1,text="GALLERY 30"}
    local id,err=GUI.blip(opts)
    if not id then opts.style=nil;opts.text=nil;id,err=GUI.blip(opts) end
    log30("MAP property style="..tostring(ux.propStyle))
    ux.garageBlip=id
    log30("MAP property "..tostring(id or err))
end
function ux.cargo(h)
    if ux.checked==h and run.now<(ux.scan or 0) then return ux.bag end
    ux.checked=h;ux.scan=run.now+1
    local bag=false
    if vise.exports.has("g30.hasLoot") then
        local ok,value=pcall(vise.exports.call,"g30.hasLoot",h)
        bag=ok and value==true
    end
    ux.bag=bag;return bag
end
function ux.syncCallBlip(p)
    local c,s=play.c,play.state
    local active=c and live30(c.handle) and (s=="ground" or s=="pickup" or s=="prepare" or s=="move" or s=="out" or s=="seat" or s=="place" or s=="coverPark")
    if not active or seat(c.handle,-1)==p then
        if ux.callBlip then ux.removeCallBlip() end
        ux.retryBlip=nil;return
    end
    local h=c.handle
    local bag=ux.cargo(h)
    local key=bag and "ride_bag" or "ride"
    local x,y,z=pos30(h)
    if not x then return end
    if ux.callBlip and ux.callBlipEntity==h and ux.kind==key then
        if run.now<(ux.nextMove or 0) then return end
        ux.nextMove=run.now+.1
        if dist2(x,y,ux.mx,ux.my)>.09 or math.abs(z-ux.mz)>.5 then
            local ok,moved=pcall(N30,"MAP::SET_BLIP_COORDS","i32,v3->b",ux.callBlip,x,y,z)
            if ok and moved then ux.mx,ux.my,ux.mz=x,y,z else ux.removeCallBlip() end
        end
        return
    end
    if run.now<(ux.retryBlip or 0) then return end
    ux.retryBlip=run.now+1
    local sprite=ux.sprite(key,"g30_phone233/"..key..".png")
    ux.mx,ux.my,ux.mz=x,y,z
    local opts={coords={x=x,y=y,z=z},color=vise.joaat("COLOR_GREEN"),scale=1,sprite=sprite,text="GALLERY 30  /  "..c.id}
    if not sprite then opts.color=vise.joaat("COLOR_GREEN") end
    if ux.callBlip then ux.removeCallBlip() end
    local id,err=GUI.blip(opts)
    if not id then opts.text=nil;id,err=GUI.blip(opts) end
    ux.callBlip=id;ux.callBlipEntity=h;ux.kind=key
    log30("MAP car "..key.." id="..tostring(id or err))
end


-- Native game sprites only. Never change the phone render target or claim car entry input.
do
    local ok,D=pcall(require,"ui_kit_draw")
    if ok then ux.D=D end
end
function ux.project(x,y,z)
    local a,b=buffer.create(16),buffer.create(16)
    if not N30("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD","v3,buf,buf->b",x,y,z,a,b) then return end
    local u,v=buffer.readf32(a,0),buffer.readf32(b,0)
    if u>0 and u<1 and v>0 and v<1 then return u*ux.D.width(),v*ux.D.height() end
end
function ux.device()
    local vi=vise.input
    if not vi.pad_connected or not vi.pad_connected() then ux.deviceName="key";return end
    if vi.is_down("E") or (not ux.padHeld() and (vi.is_down("W") or vi.is_down("A") or vi.is_down("S") or vi.is_down("D"))) then ux.keyboardUntil=run.now+1.4;ux.deviceName="key";return end
    -- The game's pad layer can mirror keyboard movement as stick input for a moment after
    -- release (observed: walking with W then stopping showed Y instead of the keyboard F).
    -- Keep the keyboard icon for a short grace period after the last keyboard input.
    if ux.keyboardUntil and run.now<ux.keyboardUntil then ux.deviceName="key";return end
    ux.deviceName=ux.deviceName or "key"
    local stick=vi.pad_axis and (math.abs(vi.pad_axis("LX") or 0)>.28 or math.abs(vi.pad_axis("LY") or 0)>.28)
    if stick or ux.padHeld() or vi.pad_is_down("A") or vi.pad_is_down("DPAD_UP") then
        local name=string.lower(tostring(vi.pad_name and vi.pad_name() or ""))
        ux.deviceName=(name:find("playstation") or name:find("dual") or name:find("ps4") or name:find("ps5") or name:find("sony") or name:find("wireless controller")) and "ps" or "xbox"
    end
end
function ux.key(x,y)
    local D=ux.D
    local white,ink={255,255,255,1},{15,17,20,1}
    if ux.deviceName=="ps" then
        D.round_rect(x-16,y-16,32,32,16,ink)
        local c={122,186,255,1}
        D.line(x-8,y-8,x+8,y+8,3,c);D.line(x-8,y+8,x+8,y-8,3,c)
    elseif ux.deviceName=="xbox" then
        if not D.icon("btn_a",x-17,y-17,34,34,white) then
            D.round_rect(x-16,y-16,32,32,16,ink)
            D.text("A",x,y-9,{size=22,face="heavy",align="center",capline=true,color={127,233,119,1}})
        end

    elseif not D.icon("key_e",x-15,y-15,30,30,white) then
        D.round_rect(x-16,y-15,32,32,4,ink)
        D.round_rect(x-15,y-15,30,30,4,white)
        D.text("E",x,y-8,{size=22,face="heavy",align="center",capline=true,color=ink})
    end
end
function ux.paint(door,progress,car,dist)
    local D=ux.D
    D.begin_frame(.016)
    if D.backend()~="game" then D.end_frame();error("missing game atlas") end
    if not ux.drawLogged or D.font_source()~=ux.drawLogged then
        ux.drawLogged=D.font_source()
        log30("UX243 draw backend=game atlas="..ux.drawLogged)
    end
    if door then
        local z=door.floor or FLOOR
        local prevX,prevY=nil,nil
        for i=0,(door.cabin and -1 or 40) do
            local a=i*math.pi/20
            local x,y=ux.project(door.x+.74*math.cos(a),door.y+.74*math.sin(a),z+.035)
            if x and prevX then
                D.line(prevX,prevY,x,y,5,{125,201,238,.22})
                D.line(prevX,prevY,x,y,1.8,{225,245,255,.95})
            end
            prevX,prevY=x,y
        end
        if progress~=nil then
            local x,y=D.width()/2,830
            if not door.cabin then x,y=ux.project(door.x,door.y,z+1.38) end
            if not x or x<48 or x>D.width()-48 or y<48 or y>990 then x,y=D.width()/2,864 end
            D.round_rect(x-25,y-25,50,50,25,{12,16,20,.76})
            ux.key(x,y)
            D.shape("ring",x-25,y-25,50,50,{255,255,255,.38})
            for i=1,math.floor(progress*48) do
                local a=(i-1)*math.pi/24-math.pi/2
                D.shape("circle",x+23*math.cos(a)-1.8,y+23*math.sin(a)-1.8,3.6,3.6,{255,255,255,1})
            end
            local label=door.label or door.back and "HOLD  /  ENTER" or "HOLD  /  EXIT"
            D.round_rect(x-92,y+30,184,26,5,{12,16,20,.78})
            D.text(label,x,y+36,{size=16,face="bold",capline=true,align="center",color={255,255,255,1}})
        end
    end
    if car then
        local a,b,c=pos30(car.handle)
        local x,y=ux.project(a,b,c+(car.roof or 1.6))
        if x and y>50 then
            local key=ux.bag and "ride_bag" or "ride"
            local pic=D.picture("g30_phone233/"..key..".png","g250_"..key)
            if pic then D.image(pic,x-18,y-18,36,36,{255,255,255,1}) end
        end
    end
    D.end_frame()
end
function Club.pad(k)
    if not vise.input.pad_is_down then return false end
    local ok,v=pcall(vise.input.pad_is_down,k)
    return ok and v==true
end
function Club.guard(p,h)
    local state=Club.status()
    if state~="owner" then return state end
    if not ctx or not ctx.writable or ctx.tx or run.phase~="away" or run.error or run.recovery or film.name or dep or pending or play.state~="idle" or loan_outstanding() then return "busy" end
    if not h or not live30(h) or using(p)~=h or not solo(h,p) then return "driver" end
    local slot=free_slot()
    if not slot then return "full" end
    for _,c in pairs(cars) do if c.handle==h then return "stored" end end
    local ok,stored=pcall(N30,"PLAYER::_HAS_PLAYER_STORED_CURRENT_VEHICLE","b->b",false)
    if not ok or type(stored)~="boolean" then return "review" end
    if stored then return "stock" end
    return "register",slot
end
function Club.paintRow(D,key,progress,device)
    D.begin_frame(.016)
    local pic=D.picture("g30_phone233/vip_"..key..".png","g254_"..key)
    if pic then
        D.image(pic,32,409,488,64,{255,255,255,1},{0,0,1,.4})
        if key=="register" then
            local glyph=D.picture("g30_phone233/hold_"..device..".png","g256_"..device)
            if glyph then D.image(glyph,386,419,108,44,{255,255,255,1}) end
            D.shape("ring",453,421,40,40,{255,255,255,.3})
            for i=1,math.floor(progress*48) do
                local a=i*math.pi/24-math.pi/2
                D.shape("circle",473+19*math.cos(a)-1.6,441+19*math.sin(a)-1.6,3.2,3.2,{255,255,255,1})
            end
        else D.image(pic,32,896,488,96,{255,255,255,1},{0,.4,1,1}) end
    end
    D.end_frame()
end
function Club.shopTick(p,x,y,z,D)
    local h=using(p)
    local key=vise.input.is_down("G")
    local stick=Club.pad("RS") or Club.pad("R3") or Club.pad("RIGHT_STICK")
    local src=key and "key" or (stick and "stick" or nil)
    local b=Club.pad("B") or Club.pad("CIRCLE")
    local exit=vise.input.just_pressed("R") or (b and not Club.b)
    Club.b=b
    if not src then Club.lock=false end
    if not h or not D or dist2(x,y,-440.91,1750.46)>2.25 or math.abs(z-3.21)>=1.5 or speed30(h)>.35 then
        Club.station=nil;Club.press=nil;return
    end
    if Club.station~=h then
        Club.station=h;Club.arrival=run.now;Club.hide=false;Club.check=0;Club.press=nil
        Club.lock=src~=nil;Club.device=nil
    end
    if exit then Club.press=nil;Club.hide=true;return end
    if Club.hide or run.now-Club.arrival<.55 then return end
    if run.now>=Club.check then
        Club.rowKey,Club.slot=Club.guard(p,h);Club.check=run.now+.25
    end
    local connected=vise.input.pad_connected and vise.input.pad_connected()
    if key or (not stick and not connected) then Club.device="key"
    elseif stick or not Club.device or Club.pad("DPAD_DOWN") or Club.pad("DPAD_UP") then
        local name=string.lower(tostring(vise.input.pad_name and vise.input.pad_name() or ""))
        Club.device=(name:find("sony") or name:find("dual") or name:find("playstation") or name:find("ps4") or name:find("ps5") or name:find("wireless controller")) and "R3" or "RS"
    end
    local progress=0
    if not src or Club.lock or Club.rowKey~="register" then
        Club.press=nil
        if src and Club.rowKey~="register" then Club.lock=true end
    else
        local q=Club.press
        if not q or q.source~=src or q.slot~=Club.slot then
            q={source=src,slot=Club.slot,model=model30(h),since=run.now}
            Club.press=q
        end
        progress=(run.now-q.since)/.8
        if progress>=1 then
            Club.press=nil;Club.lock=true
            local status,slot=Club.guard(p,h)
            if status~="register" or slot~=q.slot or not same_model(model30(h),q.model) then
                notice("登记状态变化，未写入");return
            end
            begin_deposit_tx({h=h,slot=slot,independent=true},p)
            return
        end
    end
    Club.paintRow(D,Club.rowKey,progress,Club.device)
end

function ux.tick(p,px,py,pz,inside,covered)
    if not vise.input.is_down("E") and not ux.padHeld() then ux.latch=false;ux.press=nil end
    if ux.press and (ux.press.tick~=ux.tickId or covered or film.name) then ux.press=nil end
    ux.tickId=(ux.tickId or 0)+1
    if GUI then ux.syncGarageBlip(); ux.syncCallBlip(p) end
    if not inside and not covered and not film.name and not dep and play.state=="idle" and not pending then
        local ok,err=pcall(Club.shopTick,p,px,py,pz,ux.D)
        if not ok then
            Club.press=nil
            if not Club.drawErr then Club.drawErr=true;log30("VIP row error "..tostring(err)) end
        end
    else Club.press=nil;Club.station=nil end
    local pickup=not inside and (play.state=="pickup" or play.state=="out")
    local phone=vise.gameui and vise.gameui.phone
    if (play.state~="idle" and not pickup) or covered or film.name or dep or pending or run.recovery or using(p) or (phone and phone.is_open()) then
        ux.removeDoorPrompt();ux.removeCarPrompt();return false
    end
    local door=inside and ux.doorIn or ux.doorOut
    local dd=dist2(px,py,door.x,door.y)
    local progress=nil
    if not pickup and dd<=18^2 and math.abs(pz-door.z)<=4 and run.phase==(inside and "settled" or "away") then
        if not inside and not door.floor then door.floor=V242.groundZAt(gx,gy,gz+2) or gz end
        if dd<=door.r2 then
            if ux.doorSide~=door.side or (ux.noDraw and not ux.doorPrompt) then
                ux.removeDoorPrompt();ux.doorSide=door.side
                log30("UX243 door "..door.side)
                if (not ux.D or ux.noDraw) and PH then ux.doorPrompt=PH.at(door.x,door.y,(door.floor or FLOOR)+1.0,inside and "离开展馆" or "进入展馆") end
            end
            progress=ux.hold(door.side,true)
            do
                if progress>=1 then
                    ux.removeDoorPrompt();ux.latch=true
                    if not inside and not Club.open() then gameTip("请打开 GALLERY 查看购馆或还款信息",3);return true end
                    local x,y,z=gx,gy,gz+.2
                    if door.back then x,y,z=3250,-1599,29.5 end
                    beginFilm(door.back and "REVEAL" or "EXIT")
                    film.target={x=x,y=y,z=z,back=door.back}
                    log30("UX DOOR "..door.side.." long-hold")
                    return true
                end
            end
        else ux.removeDoorPrompt() end
    else door=nil;ux.removeDoorPrompt() end
    local target,best=nil,25
    local c=play.c
    if pickup and ux.D and c and live30(c.handle) then
        local x,y,z=pos30(c.handle)
        if x and dist2(px,py,x,y)+(pz-z)^2<=25 then
            if not c.roof then
                local lo,hi=buffer.create(16),buffer.create(16)
                N30("MISC::GET_MODEL_DIMENSIONS","u64,buf,buf->",c.rec.model,lo,hi)
                c.roof=math.clamp(buffer.readf32(hi,8)+.38,.95,4)
            end
            if ux.project(x,y,z+c.roof) and N30("ENTITY::IS_ENTITY_ON_SCREEN","h->b",c.handle)
                and N30("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY","h,h,b,b->b",p,c.handle,true,false) then
                target=c
            end
        end
    end
    if (door or target) and ux.D and not ux.noDraw then
        local ok,err=pcall(function() ux.device();ux.paint(door,progress,target,math.sqrt(best)) end)
        if not ok then log30("UX243 draw error "..tostring(err));ux.noDraw=true end
    end
    if target and target.id~=ux.carId then log30("UX243 roof "..target.id);ux.carId=target.id end
    if not target then ux.carId=nil end
    return false
end


function Club.canSwap()
    if play.state~="out" or not play.c or not play.c.handle or not live30(play.c.handle) then return false end
    local h=play.c.handle
    return solo(h,nil) and speed30(h)<.35 and not ux.cargo(h)
end
function Club.returnOld(p)
    if not Club.canSwap() then return false end
    local c=play.c
    local h=c.handle
    local l=Slots.store.get(loanKey)
    if not l or l.id~=c.id or l.rid~=c.rec.rid or not Slots.same_record(l.rec,c.rec) or ctx.records[c.id] or Slots.store.get(Slots.slot_key(c.id)) then return false end
    local q=claims[c.rec.rid]
    if not q or q.h~=h or q.id~=c.id or not same_model(model30(h),c.rec.model) or near30(c.def.x,c.def.y,FLOOR+.8,2,0) then return false end
    local saved=sanitized_capture(h)
    if not saved then return false end
    Club.heal(saved)
    local rec=Slots.record_from_capture(saved,{rid=c.rec.rid,rest=c.rec.fit.rest,src="park",slot=c.id})
    if not rec or not Slots.commit_park(ctx,c.id,rec) then return false end
    if not Slots.same_record(rec,Slots.store.get(Slots.slot_key(c.id))) then recovery_fail("swap_readback",c.id,{slot=c.id});return false end
    c.rec=ctx.records[c.id];c.exp=assert(Slots.expand(c.rec,c.id))
    backToBay(c,h)
    if not clear_loan_keys() then recovery_fail("swap_loan",c.id,{slot=c.id});return false end
    cars[c.id]=c;order=sorted_order();run.occupied=#order;run.ready=#order
    ux.removeCallBlip()
    resetPlay()
    log30("SWAP parked "..c.id)
    return true
end

local function fleet(action,id,rid,chk)
    if action=="finance" or action=="buy" or action=="repay" then
        if not ctx or not ctx.writable or run.error or run.recovery or film.name then return "busy" end
        return Club.pay(action)
    end
    local result={contract=Club.info(),cooldown=Club.left(),phase=run.phase,state=play.state,count=run.occupied or 0,outCount=0,status=dispatchStatus,items={}}
    if not ctx or run.error or run.phase=="boot" then result.status="offline" return result end
    if run.recovery then
        result.status="recovery"
        result.canCall=false
        result.recovery={kind=run.recovery.kind,detail=run.recovery.detail}
        if action=="request" then return "recovery" end
        return result
    end
    local swap=Club.canSwap()
    local ready=Club.open() and Club.left()==0 and not film.name and not pending and not dep and (play.state=="idle" or swap) and run.phase=="away"
        and run.failed+run.blocked==0 and not ctx.tx and ctx.writable and not run.error
    if action=="request" then
        local c=cars[id]
        if not ready then return "busy" end
        if not c or c.rec.rid~=rid or c.rec.chk~=chk or c.state~="ready" then return "changed" end
        pending={id=id,rid=rid,chk=chk}
        dispatchStatus="queued"
        return "queued"
    end
    result.canCall=ready==true
    local outCount=0
    for _,k in ipairs(Slots.ORDER) do
        local c=cars[k]
        local outside=play.c and play.c.id==k and play.state=="out"
        if outside then c=play.c end
        if c then
            local r=c.rec
            if outside then outCount=outCount+1 end
            table.insert(result.items,{id=k,rid=r.rid,chk=r.chk,name=tostring(r.name or k),out=outside==true,
                engine=math.floor((r.cond.eh or 0)*100+.5),body=math.floor((r.cond.bh or 0)*100+.5)})
        end
    end
    result.outCount=outCount
    result.reserved=outCount>0 and play.c and play.c.id or nil
    return result
end
local function sendToGate(p,px,py,pz,inside)
    local req=pending
    pending=nil
    local c=cars[req.id]
    local function reject(reason, detail)
        dispatchStatus=reason
        log30("PHONE rejected "..reason..(detail and (" detail="..tostring(detail)) or ""))
    end
    if inside or not is_finite(pz) then return reject("distance") end
    local swap=Club.canSwap()
    if not Club.open() or Club.left()>0 or using(p) or (play.state~="idle" and not swap) or film.name or run.phase~="away" or ctx.tx or not ctx.writable or (not swap and vise.storage.get(loanKey)) then return reject("busy") end
    local changed_why = nil
    if not c then changed_why="no_car"
    elseif not controlled(c) then changed_why="not_controlled state="..tostring(c.state)
    elseif not c.rec.fit then changed_why="no_fit"
    elseif c.rec.rid~=req.rid then changed_why="rid"
    elseif c.rec.chk~=req.chk then changed_why="chk="..tostring(c.rec.chk).." want="..tostring(req.chk)
    elseif not Slots.same_record(c.rec,vise.storage.get(Slots.slot_key(c.id))) then changed_why="disk_mismatch"
    else
        local vok, verrs = Slots.verify(c.rec,V.capture(c.handle),nil,{slot=c.def})
        if not vok then changed_why="verify:"..table.concat(verrs or {}," | "):sub(1,200) end
    end
    if changed_why then return reject("changed",changed_why) end
    local d = V242.chooseRoadDrop(px,py,pz,clearDrop)
    if not d then return reject("blocked","no safe road within 30m") end
    if dist2(px,py,d.x,d.y)<3.5^2 or not clearDrop(d.x,d.y,d.z) then return reject("blocked", string.format("drop=%.1f,%.1f", d.x, d.y)) end
    if swap and not Club.returnOld(p) then return reject("busy") end
    if not Slots.begin_take(ctx,c.id,c.rec.rid) then return reject("busy") end
    play.c=c
    play.remote=true
    play.drop=d
    Club.mark()
    dispatchStatus="arriving"
    state("delivery")
    N30("STREAMING::REQUEST_COLLISION_AT_COORD","v3->",d.x,d.y,d.z)
end
local function delivery(p,h,c,t,px,py)
    local d = play.drop or V242.GATE_DROP
    if play.state=="delivery" then
        if t<.45 then return end
        if using(p) or not controlled(c) or dist2(px,py,d.x,d.y)<3.5^2 or dist2(px,py,d.x,d.y)>40^2 or not clearDrop(d.x,d.y,d.z) then
            assert(Slots.abort_take(ctx))
            resetPlay()
            dispatchStatus="blocked"
            return
        end
        place30(h,{x=d.x,y=d.y,hd=d.hd},d.z+.35)
        apply_show(h,true)
        N30("VEHICLE::SET_VEHICLE_DOORS_LOCKED","h,i32->",h,1)
        state("ground")
        return
    end
    if play.state=="ground" then
        N30("STREAMING::REQUEST_COLLISION_AT_COORD","v3->",d.x,d.y,d.z)
        if t>6 then state("undo") return end
        if t>.25 and streamed(h) and N30("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY","h,b,i32,b->b",h,true,0,true) then
            local ax,ay,az=pos30(h)
            if not ax or dist2(ax,ay,d.x,d.y)>4 or math.abs(az-d.z)>2.4 then state("undo");return end
            dispatchStatus="arrived"
            gameTip(string.format("车辆已送达 · %s · %.0f 米",c.id,math.sqrt(dist2(px,py,d.x,d.y))),3)
            state("pickup")
        end
        return
    end
    local v=using(p)
    if v==h and solo(h,p) then
        play.stable,play.grounded,play.lastZ=nil,true,nil
        state("prepare")
    elseif not v and solo(h,nil) and (t>60 or dist2(px,py,d.x,d.y)>35^2 or vise.input.just_pressed("U")) then
        state("undo")
    end
end

local samples={}
local function observe(p,x,y,z)
 if not vise.input.just_pressed("F6") then return end
 local h=using(p)
 if not h then log30("SHOP on foot") return end
 local snap=V.capture(h)
 if not snap then log30("SHOP capture failed") return end
 local rec=Slots.record_from_capture(snap,{rid="shop-observation",slot="L01",src="park"})
 if not rec then log30("SHOP incomplete snapshot") return end
 local last=samples.last
 local function same(k)
  if not last then return "-" end
  local function equal(a,b)
   if type(a)~="table" or type(b)~="table" then return a==b end
   for k,v in pairs(a) do if not equal(v,b[k]) then return false end end
   for k in pairs(b) do if a[k]==nil then return false end end
   return true
  end
  return tostring(not equal(last.rec[k],rec[k]))
 end
 log30(string.format("SHOP sample pos=%.1f,%.1f,%.1f model=%s sameHandle=%s paintChanged=%s modsChanged=%s plateChanged=%s",
 x,y,z,tostring(rec.name),tostring(last~=nil and last.h==h),same("paint"),same("mods"),same("plate")))
 samples.last={h=h,rec=rec}
end

local function driveTick(p,px,py,pz,inside)
    observe(p,px,py,pz)
    if dep then depositTick(p,px,py,pz,inside); return true end
    if pending then sendToGate(p,px,py,pz,inside) return true end
    local s,c=play.state,play.c
    local t=run.now-play.since
    if s=="idle" then
        if not inside then
            local vdbg=using(p)
            if vdbg and run.phase=="away" and dist2(px,py,gx,gy)<=5^2 and math.abs(pz-gz)<4 and run.now>=(ux.vipTip or 0) then
                ux.vipTip=run.now+3
                gameTip(Club.open() and "请先到喷漆室选择登记至展览馆" or "请先在 GALLERY 购买展馆或补缴欠款",2.5)
            end
            if vdbg and live30(vdbg) and run.phase~="away" and not (play.dbgP and run.now-play.dbgP<2) then
                play.dbgP=run.now
                log30("DEPOSIT probe phase="..tostring(run.phase).." err="..tostring(run.error).." rec="..tostring(run.recovery~=nil).." film="..tostring(film.name))
            end
            return false
        end
        if run.phase~="settled" or run.failed+run.blocked>0 then return false end
        -- V2.4.2: sitting in a gallery car + starting the engine triggers the normal EXIT take.
        local vseat=using(p)
        if vseat and live30(vseat) then
            local gcar=nil
            for _,gid in ipairs(order) do local q=cars[gid]; if q and q.handle==vseat then gcar=q; break end end
            if gcar and solo(vseat,p) and controlled(gcar,p)
                and not film.name and not pending and not dep then
                if ux.cabin("drive:"..gcar.id,true,"HOLD  /  EXIT") then beginDrive(gcar,p) end
                return true
            end
        end

        set_hud("GALLERY 30","")
        return false
    end
    local h=c.handle
    local q=claims[c.rec.rid]
    if not q or q.h~=h or q.id~=c.id or not live30(h) or not same_model(model30(h),c.rec.model) then
        error("lost vehicle; restart to recover")
    end
    local v=using(p)
    local x,y,z=pos30(h)
    if s=="delivery" or s=="ground" or s=="pickup" then
        delivery(p,h,c,t,px,py)
        return true
    end
    if s=="request" then
        if t<.4 then return true end
        local vseat=(v==c.handle and solo(c.handle,p)) and p or nil
        if not inside or (v and not vseat) or not controlled(c,vseat) or not clearDrop() or dist2(px,py,c.def.x,c.def.y)>16 then
            resetPlay() notice("Exit blocked or player moved") return true
        end
        if not Slots.begin_take(ctx,c.id,c.rec.rid) then resetPlay() notice("Storage busy") return true end
        beginFilm("EXIT")
        state("coverExit")
    elseif s=="coverExit" then
        if not coveredNow() then
            if t>2.5 then
                endFilm("no_cover")
                assert(Slots.abort_take(ctx))
                resetPlay()
                notice("No picture - departure cancelled")
            end
            return true
        end
        local vseat=(v==c.handle and solo(c.handle,p)) and p or nil
        if not inside or (v and not vseat) or not controlled(c,vseat) or not clearDrop() then
            endFilm("cancel")
            assert(Slots.abort_take(ctx))
            resetPlay()
            return true
        end
        if vseat then
            -- Seated start: the player is in the bay car before EXIT. After the cover is up,
            -- warp them out and wait until they are on foot before placing the car outside.
            if not play.ejecting then
                play.ejecting=true
                N30("PED::_WARP_PED_OUT_OF_VEHICLE","h->",p)
                log30("SEAT START ejecting driver after cover")
            end
            if using(p) then
                if t>6 then endFilm("cancel"); assert(Slots.abort_take(ctx)); resetPlay(); return true end
                return true
            end
        end
        play.ejecting=nil
        state("place")
        N30("VEHICLE::SET_VEHICLE_DOORS_LOCKED","h,i32->",h,1)
        place30(h,{x=dx,y=dy,hd=(gh+math.pi)%(2*math.pi)},gz+.35)
        N30("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY","h,b,i32,b->b",h,true,0,true)
    elseif s=="place" and t>.35 then
        if v or not inside or not solo(h,nil) or dist2(x,y,dx,dy)>4 or math.abs(z-gz)>2.4 then
            state("undo") return true
        end
        state("seat")
        N30("PED::SET_PED_INTO_VEHICLE","h,h,i32->",p,h,-1)
    elseif s=="seat" then
        if v==h and solo(h,p) then
            play.stable,play.grounded,play.lastZ=nil,nil,nil
            N30("VEHICLE::SET_VEHICLE_ENGINE_ON","h,b,b,b->",h,true,true,false)
            state("prepare")
        elseif t>4 or (v and v~=h) then state("undo")
        elseif t>.6 and not play.retry and not v and solo(h,nil) then
            play.retry=true
            N30("TASK::TASK_WARP_PED_INTO_VEHICLE","h,h,i32->",p,h,-1)
        end
    elseif s=="prepare" then
        departure(c,h,p,t,v,x,y,z)
    elseif s=="move" then
        if t>.7 and t<2 and v==h and not N30("VEHICLE::GET_IS_VEHICLE_ENGINE_RUNNING","h->b",h) then
            N30("VEHICLE::SET_VEHICLE_ENGINE_ON","h,b,b,b->",h,true,true,false)
        end
        set_hud("Drive to confirm  "..c.id,"[U] Cancel before moving")
        if v~=h or not solo(h,p) or t>25 or vise.input.just_pressed("U") then state("undo")
        elseif N30("VEHICLE::GET_IS_VEHICLE_ENGINE_RUNNING","h->b",h) and (dist2(x,y,play.x,play.y)>=1.5^2 or (speed30(h)>=1.2 and dist2(x,y,play.x,play.y)>=.8^2)) then
            -- Persist the loan (with last outside position for a conservative restart check)
            -- BEFORE clearing the slot record. A crash between these two writes is recovered
            -- at boot: the slot record is still there and the matching loan is simply dropped.
            local loanRec = { v = 1, id = c.id, rid = c.rec.rid, rec = c.rec, t = Slots.now(), last = { x = x, y = y, z = z } }
            if not Slots.store.set(loanKey, loanRec) then state("undo") return true end
            local item = Slots.store.get(loanKey)
            if type(item) ~= "table" or item.v ~= 1 or item.id ~= c.id or item.rid ~= c.rec.rid
                or not Slots.same_record(c.rec, item.rec) then state("undo") return true end
            if not Slots.commit_take(ctx,c.id,c.rec.rid) then state("undo") return true end
            table.remove(order,assert(table.find(order,c.id)))
            cars[c.id]=nil
            run.occupied=#order
            run.ready=#order
            run.inside=false
            hide_all()
            run.phase="away"
            state("out")
        end
    elseif s=="undo" then
        if t>6 then error("rollback blocked; restart to recover") end
        if v==h then N30("PED::_WARP_PED_OUT_OF_VEHICLE","h->",p) return true end
        if (v and not play.remote) or not solo(h,nil) then return true end
        assert(Slots.same_record(c.rec,vise.storage.get(Slots.slot_key(c.id))))
        assert(Slots.abort_take(ctx))
        if vise.storage.get(loanKey) or vise.storage.get(legacyLoanKey) then assert(clear_loan_keys()) end
        backToBay(c,h)
        if play.remote then
            resetPlay()
            dispatchStatus="cancelled"
            return true
        end
        apply_show(h,true)
        walkHome(p)
        run.inside=true
        resetPlay()
        notice("Drive cancelled")
    elseif s=="out" then
        local d=math.sqrt(dist2(x,y,gx,gy))
        local bx,by=buffer.create(16),buffer.create(16)
        play.marker=nil
        if N30("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD","v3,buf,buf->b",gx,gy,gz+.8,bx,by)==true then
            play.marker={buffer.readf32(bx,0),buffer.readf32(by,0)}
        end
        local top=string.format("%s  OUT    %d / 30   Gate %.1f m",c.id,run.occupied,d)
        local hint="Return to CITY GALLERY"
        if v~=h or not solo(h,p) then hint="Drive the checked-out car to return it"
        elseif d<=4.8 then hint="Stop and hold E / A / X" end
        if play.untilTime and run.now<play.untilTime then hint=play.note end
        set_hud(top,hint)
        if v~=h or d>4.8 or math.abs(z-gz)>3 then return true end
        local ready=solo(h,p) and speed30(h)<=.35 and t>=2
        if not ux.cabin("park:"..c.id,ready,ready and "HOLD  /  PARK" or "STOP  /  WAIT") then return true end
        if near30(c.def.x,c.def.y,FLOOR+.8,2,0) then notice("Bay blocked") return true end
        N30("ENTITY::FREEZE_ENTITY_POSITION","h,b->",h,true)
        N30("VEHICLE::SET_VEHICLE_ENGINE_ON","h,b,b,b->",h,false,true,false)
        beginFilm("REVEAL")
        state("coverPark")
    elseif s=="coverPark" then
        if t>2.5 or v~=h or not solo(h,p) then
            N30("ENTITY::FREEZE_ENTITY_POSITION","h,b->",h,false)
            state("out")
            return true
        end
        if not coveredNow() then return true end
        play.still=nil
        state("exitSeat")
        N30("PED::_WARP_PED_OUT_OF_VEHICLE","h->",p)
    elseif s=="exitSeat" then
        local function resumeOutside(reason)
            N30("ENTITY::FREEZE_ENTITY_POSITION","h,b->",h,false)
            state("out")
            notice(reason)
        end
        if t>6 then resumeOutside("Parking timed out") return true end
        if v or not solo(h,nil) then play.still=nil return true end
        if N30("VEHICLE::GET_IS_VEHICLE_ENGINE_RUNNING","h->b",h) then
            N30("VEHICLE::SET_VEHICLE_ENGINE_ON","h,b,b,b->",h,false,true,false)
            play.still=nil
            return true
        end
        play.still=play.still or run.now
        if run.now-play.still<1.25 then return true end
        if near30(c.def.x,c.def.y,FLOOR+.8,2,0) then resumeOutside("Bay blocked") return true end
        local saved=V.capture(h)
        if not saved or not saved.condition or not saved.lights or not saved.lights.groups then
            resumeOutside("Incomplete capture") return true
        end
        -- Do not persist the driver's brake/turn signals or a running engine.
        saved.condition.engine_running=false
        for _,g in ipairs(saved.lights.groups) do
            if g.name=="headlights" or g.name=="brake" or g.name=="indicator_left" or g.name=="indicator_right" then
                g.on=false
                g.flag=false
            end
        end
        Club.heal(saved)
        local rec,err=Slots.record_from_capture(saved,{rid=c.rec.rid,rest=c.rec.fit.rest,src="park",slot=c.id})
        if not rec or not same_model(model30(h),rec.model) then resumeOutside("Capture failed "..tostring(err)) return true end
        play.nextRec=rec
        local ok,err=Slots.commit_park(ctx,c.id,play.nextRec)
        if not ok then
            N30("ENTITY::FREEZE_ENTITY_POSITION","h,b->",h,false)
            state("out") notice("Save failed "..tostring(err)) return true
        end
        c.rec=ctx.records[c.id]
        c.exp=assert(Slots.expand(c.rec,c.id))
        backToBay(c,h)
        -- Storage write + readback + landing verification must all pass before the loan is cleared.
        if not Slots.same_record(c.rec, Slots.store.get(Slots.slot_key(c.id))) then
            recovery_fail("return_readback_mismatch", "slot="..c.id, {slot=c.id,rid=c.rec.rid})
            return true
        end
        local rx,ry,rz = pos30(h)
        local vok, verrs = Slots.verify(c.rec, V.capture(h), { x = rx, y = ry, z = rz, heading = heading30(h), body_health = body30(h), minz = nil }, { slot = c.def })
        if not vok then
            recovery_fail("return_landing_verify_failed", table.concat(verrs or {}, " | "):sub(1, 240), {slot=c.id,rid=c.rec.rid})
            return true
        end
        local okc, kl = clear_loan_keys()
        if not okc then recovery_fail("loan_clear_failed", tostring(kl), {slot=c.id,rid=c.rec.rid}) return true end
        cars[c.id]=c
        table.insert(order,c.id)
        run.occupied=#order
        if Club.open() then walkHome(p) end
        resetPlay()
        notice("Parked "..c.id)
    end
    return true
end

-- ============================================================================
-- V2.4 显式测试模式（仅当 profile 里的 g30:testmode == true；默认关闭）。
-- 只用于给实测“摆位/造一辆外来改装车”，不替代真实存车/取车/叫车/归还逻辑。
--   F7 spawn external modified fixture at gate and seat player
--   F8 put the current driver car at the gate (return positioning)
--   F9 recolor current driver car from g30:test_recolor fixture
--   F10 teleport player on foot 24 m from gate (too-far case)
--   F11 teleport player on foot to gate
--   F12 spawn a blocker car on the phone drop point
-- ============================================================================
local testmode = false
local teststate = { job = nil, apply = nil }
if testmode then log30("TESTMODE enabled (explicit fixture profile)") end

local function test_fixture_expand(key, slot)
    local rec = Slots.store.get(key)
    if type(rec) ~= "table" then return nil, "missing " .. tostring(key) end
    local ok, why = Slots.validate_record(rec)
    if not ok then return nil, "invalid " .. tostring(key) .. ": " .. tostring(why) end
    return Slots.expand(rec, slot)
end

local function test_spawn(kind, sx, sy, heading)
    local exp, why = test_fixture_expand("g30:test_fixture", "L01")
    if not exp then log30("[G30T] spawn " .. kind .. " refused: " .. tostring(why)); return end
    local okj, job = pcall(V.spawn, exp, sx, sy, gz + 0.6, heading, {
        queue = false, freeze = true, delete_on_fail = false, place_on_ground = true,
        locate_radius = 3.5, timeout = 25.0,
    })
    if not okj or type(job) ~= "table" then log30("[G30T] spawn " .. kind .. " call failed: " .. tostring(job)); return end
    teststate.job = { kind = kind, job = job }
    log30(string.format("[G30T] spawn_%s queued pos=%.2f,%.2f model=%s mods=%d", kind, sx, sy, tostring(exp.model.hash), #exp.mods.installed))
end

local function testTick(p, dt)
    if teststate.engineAt and run.now >= teststate.engineAt then
        teststate.engineAt = nil
        local vh = using(p)
        if vh and live30(vh) then
            N30("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", vh, true, true, false)
            log30("[G30T] engine started in gallery car slot=" .. tostring(teststate.engineSlot) .. " (auto-exit expected)")
        else log30("[G30T] engine test: not seated") end
    end
    -- V2.4.2 automated foreground-free regression driver (only g30:testmode + g30:test_auto string).
    do
        local okc, cfg = pcall(Slots.store.get, "g30:test_auto")
        if okc and type(cfg) == "string" and not teststate.auto then
            teststate.auto = { mode = cfg, t0 = run.now, stage = "wait_ready" }
            log30("[G30A] auto scenario queued mode=" .. cfg)
        end
        local a = teststate.auto
        if a then
            if a.stage == "wait_ready" then
                if run.phase == "settled" and run.ready == run.occupied and run.occupied > 0 and run.now - a.t0 > 1.5 then
                    a.stage = "hold"; ux.testHoldUntil = run.now + 1.05
                    log30("[G30A] synthetic door hold 1.05s at entrance (doorSide=" .. tostring(ux.doorSide) .. ")")
                end
            elseif a.stage == "hold" then
                if run.now - a.t0 > 3.0 then a.stage = "wait_gate"; log30("[G30A] hold window done state=" .. tostring(play.state) .. " phase=" .. tostring(run.phase)) end
            elseif a.stage == "wait_gate" then
                if not film.name and run.phase == "away" and play.state == "idle" and not dep and not pending then
                    a.stage = "move_road"
                    if using(p) then pcall(N30, "PED::_WARP_PED_OUT_OF_VEHICLE", "h->", p) end
                    pcall(N30, "STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", -499.66, 1130.63, 2.2)
                    pcall(N30, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", p, -499.66, 1130.63, 2.20, false, false, false, 0)
                    a.roadT = run.now
                    log30("[G30A] at gate after door hold -> teleported to -499.66,1130.63,2.20 (21.8m from gate)")
                elseif run.now - a.t0 > 26 then
                    a.stage = "failed"; log30("[G30A] FAIL door travel did not reach gate state=" .. tostring(play.state) .. " phase=" .. tostring(run.phase))
                end
            elseif a.stage == "move_road" then
                if run.now - a.roadT > 1.2 then
                    local pick = nil
                    for _, id in ipairs(order) do local c = cars[id]; if c and c.rec then pick = c; break end end
                    if pick and play.state == "idle" and not film.name then
                        local action=fleet("request",pick.id,pick.rec.rid,pick.rec.chk);log30("[G30A] production request "..tostring(action))
                        a.pick = pick.id; a.stage = "sent"
                        log30("[G30A] pending phone request slot=" .. pick.id .. " from road point (calls sendToGate via production tick)")
                    end
                end
            elseif a.stage == "sent" then
                if play.state == "pickup" or play.state == "prepare" then
                    a.stage = "arrived"
                    local d = play.drop
                    log30(string.format("[G30A] PHONE ARRIVED slot=%s drop=%s state=%s", tostring(a.pick), d and string.format("%.2f,%.2f,%.2f hd=%.3f src=%s", d.x, d.y, d.z, d.hd, d.src) or "nil", play.state))
                elseif run.now - a.t0 > 48 then
                    a.stage = "failed"; log30("[G30A] FAIL phone delivery timeout state=" .. tostring(play.state) .. " phase=" .. tostring(run.phase))
                end
            end
        end
    end
    if teststate.seatCheck and run.now >= teststate.seatCheck then
        teststate.seatCheck = nil
        local vh = using(p)
        log30("[G30T] seat check using=" .. (vh and tostring(vh) or "nil") .. " solo=" .. tostring(vh and solo(vh, p) or false))
    end
    if teststate.job then
        local tj = teststate.job
        pcall(V.update, dt)
        local job = tj.job
        if job.done then
            teststate.job = nil
            if job.ok and job.handle and live30(job.handle) then
                local h = job.handle
                log30(string.format("[G30T] spawn_%s ready h=%s model=%s", tj.kind, tostring(h), tostring(job.snapshot and job.snapshot.model and job.snapshot.model.hash)))
                if tj.kind == "external" then
                    pcall(N30, "PED::SET_PED_INTO_VEHICLE", "h,h,i32->", p, h, -1)
                    pcall(N30, "VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", h, true, true, false)
                    pcall(N30, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, false)
                    pcall(N30, "TASK::TASK_WARP_PED_INTO_VEHICLE", "h,h,i32->", p, h, -1)
                    teststate.seatCheck = run.now + 1.2
                    log30("[G30T] external seat requested; press E to deposit")
                end
            else
                log30(string.format("[G30T] spawn_%s failed code=%s err=%s", tj.kind, tostring(job.error_code), tostring(job.error)))
            end
        end
        return
    end
    if teststate.apply then
        local job = teststate.apply
        pcall(V.update, dt)
        if job.done then
            teststate.apply = nil
            if job.ok then
                local h = job.handle
                local s = h and V.capture(h)
                log30(string.format("[G30T] recolor applied ok paint.primary=%s rgb=%s", tostring(s and s.paint and s.paint.primary and s.paint.primary.item), tostring(s and s.paint and s.paint.primary and s.paint.primary.hex)))
            else
                log30("[G30T] recolor failed code=" .. tostring(job.error_code) .. " err=" .. tostring(job.error))
            end
        end
        return
    end
    if vise.input.just_pressed("F7") then
        if run.phase ~= "away" or dep or pending or run.recovery then
            log30("[G30T] F7 refused phase=" .. tostring(run.phase) .. " dep=" .. tostring(dep ~= nil))
        else
            test_spawn("external", gx + 3.0 * math.sin(gh), gy - 3.0 * math.cos(gh), (gh + math.pi) % (2 * math.pi))
        end
    elseif vise.input.just_pressed("F8") then
        local h = using(p)
        if h and live30(h) then
            pcall(N30, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, false)
            pcall(N30, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, gx, gy, gz, false, false, false, 0)
            pcall(N30, "ENTITY::SET_ENTITY_HEADING", "h,f32->", h, gh)
            pcall(N30, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", h, 0, 0, 0)
            pcall(N30, "VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", h, true, true, false)
            log30(string.format("[G30T] driver placed at gate state=%s play=%s", tostring(play.state), tostring(play.c and play.c.id)))
        else
            log30("[G30T] F8 refused: not in a vehicle")
        end
    elseif vise.input.just_pressed("F9") then
        local h = using(p)
        local other, why = test_fixture_expand("g30:test_recolor", "R05")
        if not h or not live30(h) or not other then
            log30("[G30T] F9 refused: " .. tostring(why or "not in a vehicle"))
        else
            local snap = V.capture(h)
            if not snap or not snap.paint then log30("[G30T] F9 capture failed")
            else
                snap.paint = other.paint
                local okj, job = pcall(V.apply_snapshot, h, snap, { mode = "paint" })
                if okj and type(job) == "table" then
                    teststate.apply = job
                    log30("[G30T] recolor requested from fixture; waiting apply")
                else
                    log30("[G30T] recolor call failed: " .. tostring(job))
                end
            end
        end
    elseif vise.input.just_pressed("K") then
        teststate.far = not teststate.far
        if using(p) then pcall(N30, "PED::_WARP_PED_OUT_OF_VEHICLE", "h->", p) end
        local fx = teststate.far and (gx + 24) or gx
        pcall(N30, "STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", fx, gy, gz)
        pcall(N30, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", p, fx, gy, gz, false, false, false, 0)
        log30("[G30T] far toggle=" .. tostring(teststate.far) .. " player placed on foot at x=" .. tostring(fx))
    elseif vise.input.just_pressed("F11") then
        if using(p) then pcall(N30, "PED::_WARP_PED_OUT_OF_VEHICLE", "h->", p) end
        pcall(N30, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", p, gx, gy, gz, false, false, false, 0)
        -- During phone delivery the target car is still the registered L01 handle;
        -- its state is pickup/prepare so the normal delivery transition accepts v==h.
        local nearh = nil
        if play.c and play.c.handle and live30(play.c.handle)
            and (play.state == "pickup" or play.state == "prepare" or play.state == "move" or play.state == "ground") then
            nearh = play.c.handle
        else
            nearh = near30(gx, gy, gz, 9, 0)
        end
        if nearh then
            local isgal = false
            for _, gid in ipairs(order) do local gc = cars[gid]; if gc and gc.handle == nearh then isgal = true; break end end
            if not isgal or (play.c and nearh == play.c.handle and (play.state == "pickup" or play.state == "prepare" or play.state == "move")) then
                pcall(N30, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", nearh, false)
                pcall(N30, "TASK::TASK_WARP_PED_INTO_VEHICLE", "h,h,i32->", p, nearh, -1)
                log30("[G30T] player placed at gate; requested seat in delivery/external vehicle state=" .. tostring(play.state))
                return
            end
        end
        log30("[G30T] player placed on foot at gate")
    elseif vise.input.just_pressed("F5") then
        local px2, py2, pz2 = pos30(p)
        V242.logRoadProbe("F5", px2, py2, pz2)
    elseif vise.input.just_pressed("H") then
        if using(p) then pcall(N30, "PED::_WARP_PED_OUT_OF_VEHICLE", "h->", p) end
        pcall(N30, "STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", -499.66, 1130.63, 2.2)
        pcall(N30, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", p, -499.66, 1130.63, 2.20, false, false, false, 0)
        log30("[G30T] test teleport to user road point -499.66,1130.63,2.20")
    elseif vise.input.just_pressed("G") then
        local gc = nil
        for _, gid in ipairs(order) do local x = cars[gid]; if x and controlled(x) and x.handle then gc = x; break end end
        if gc then
            pcall(N30, "TASK::TASK_WARP_PED_INTO_VEHICLE", "h,h,i32->", p, gc.handle, -1)
            teststate.engineAt = run.now + 1.4
            teststate.engineSlot = gc.id
            log30("[G30T] TASK_WARP into gallery car " .. tostring(gc.id) .. " (engine start should auto-exit)")
        else log30("[G30T] G refused: no ready gallery car") end
    elseif vise.input.just_pressed("F12") then
        if run.phase ~= "away" or teststate.job then log30("[G30T] F12 refused")
        else test_spawn("blocker", dx, dy, 0) end
    elseif vise.input.just_pressed("J") then
        local phone = vise.gameui and vise.gameui.phone
        if type(phone) == "table" and type(phone.home_apps) == "function" then
            local apps, aerr = phone.home_apps()
            if type(apps) == "table" then
                for i, a in ipairs(apps) do
                    if type(a) == "table" then
                        log30(string.format("[G30T] home_app[%d] id=%s label=%s", i, tostring(a.id), tostring(a.label or a.name)))
                    end
                end
            else log30("[G30T] home_apps err=" .. tostring(aerr)) end
            if type(phone.selected_app) == "function" then
                local sel, serr = phone.selected_app()
                if type(sel) == "table" then log30(string.format("[G30T] selected id=%s label=%s", tostring(sel.id), tostring(sel.label or sel.name)))
                else log30("[G30T] selected err=" .. tostring(serr)) end
            end
        else log30("[G30T] phone.home_apps unavailable") end
    end
end

local function tick30(dt)
    updateFilm(dt)
    if run.error or not vise.native.available() then return end
    local p = N30("PLAYER::PLAYER_PED_ID", "->h")
    if not live30(p) then return end
    run.now = run.now + math.min(tonumber(dt) or 0.016, 0.1)
    local px, py, pz = pos30(p)
    local inside = Slots.in_hall(px, py, pz)
    if testmode then testTick(p, dt or 0.016) end
    Club.tick(inside)

    if inside and run.phase=="settled" and not Club.open() and not film.name and not dep and play.state=="idle" and not using(p) and not run.recovery then
        N30("STREAMING::REQUEST_COLLISION_AT_COORD","v3->",gx,gy,gz)
        N30("ENTITY::SET_ENTITY_COORDS_NO_OFFSET","h,v3,b,b,b,f32->",p,gx,gy,gz+.2,false,false,false,0)
        return
    end
    local covered=duringCut(p,inside)
    if ux.tick(p,px,py,pz,inside,covered) then return end
    if not covered and driveTick(p,px,py,pz,inside) then return end

    run.inside = inside

    if run.phase == "boot" then
        do_boot()
    end
    if run.phase == "fitfix" then fitfix_step(); return end
    if run.phase == "boot" or run.error then return end
    if run.recovery then
        set_hud("GALLERY 30  ·  RECOVERY CONFLICT", "待恢复：" .. tostring(run.recovery.kind) .. " · 已暂停存取，请查看日志")
        return
    end

    -- 进馆：idle/away -> loading（只碰占用位；空馆直接 settled）。
    -- V2.4: 启动/重载时玩家可能在馆外（例如刚存完车就退出）。此时也要在后台加载
    -- 已占车位（车隐藏），完成后再转 away；否则 F4 回馆和手机 canCall 都会卡在 idle。
    if (run.phase == "idle" or (inside and run.phase == "away")) and not run.recovery then
        start_load()
        return
    end
    if run.phase=="preparing" then prepare_batch();return end
    -- 离馆：settled -> 隐藏 -> away；loading 中离馆则让后台跑完（完成的车隐藏），finish 后进 away
    if not inside and run.phase == "settled" then
        hide_all()
        run.phase = "away"
    end
    if run.phase == "loading" then
        if not inside and not run.away_hidden then
            -- loading 中离馆：把已显示的车先隐藏；后台继续恢复/校验，完成后直接以 hidden 状态结束
            hide_all()
            run.away_hidden = true
        elseif inside and run.away_hidden then
            -- loading 中又回来：把已 ready 的车重新显示（未校验的等 verify 通过时再显示）
            for _, id in ipairs(order) do
                local c = cars[id]
                if c and controlled(c) then apply_show(c.handle, true) end
            end
            run.away_hidden = false
            log30("RESHOW ready cars (re-entered during loading)")
        end
        advance(dt)
    end
    recompute_elapsed()
end

-- ---------------------------------------------------------------------------
-- 注册：exports 门 + on_tick + on_unload + 可选 on_hud
-- ---------------------------------------------------------------------------
local function register_gate()
    if type(vise.exports) == "table" and type(vise.exports.provide) == "function" then
        local ok, err = pcall(vise.exports.provide, Slots.GATE_EXPORT, gate_fn)
        if ok then
            G30._gate_registered = true
            log30("GATE export=" .. Slots.GATE_EXPORT .. " registered")
        else
            log30("WARN gate export failed: " .. tostring(err))
        end
    else
        log30("WARN vise.exports unavailable; studio will fall back after hold timeout")
    end
end

local okcat, cat_errs = Slots.check_catalogs(V)
if not okcat then
    run.error="catalog"
    log30("BLOCKED CATALOG MISMATCH: " .. table.concat(cat_errs or {}, "; "))
else
    log30(string.format("catalogs ok (paint=%d lights=%d) schema=%s cap=%d", #Slots.PAINT_KEYS, #Slots.LIGHT_GROUPS, Slots.SCHEMA, Slots.CAPACITY))
end
register_gate()
vise.exports.provide("g30.fleet",fleet)

if type(vise.ui) == "table" and type(vise.ui.on_hud) == "function" then
    local okh = pcall(vise.ui.on_hud, function()
        if film.name then drawFilm() return end
        if not G30.CFG.hud then return end
        if play.marker and play.state=="out" then
            local w,h=vise.ui.viewport_size()
            local x,y=play.marker[1]*w,play.marker[2]*h
            if x>64 and x<w-64 and y>36 and y<h-12 then
                vise.ui.draw_rect(x-61,y-28,122,26,0.02,0.04,0.06,.83,5)
                vise.ui.draw_text(x-49,y-24,"CITY GALLERY",.58,.95,1,1)
                vise.ui.draw_rect(x-3,y,6,6,.40,.96,1,1,3)
            end
        end
        local h = G30._hud
        if type(h) ~= "table" or h.text == nil then return end
        vise.ui.draw_text(28, 24, h.text, 1, 1, 1, 0.92)
        if h.sub ~= nil then vise.ui.draw_text(28, 46, h.sub, 0.80, 0.90, 1, 0.86) end
    end)
    if not okh then log30("WARN on_hud unavailable; progress is log/export only") end
end

vise.on_tick(function(dt)
    local ok, err = pcall(tick30, dt)
    if not ok then
        endFilm("error")
        run.error = "tick_error"
        set_hud("Gallery stopped. Restart lab for recovery",tostring(err):sub(1,100))
        if play.c and (play.state=="exitSeat" or play.state=="coverPark") then pcall(N30,"ENTITY::FREEZE_ENTITY_POSITION","h,b->",play.c.handle,false) end
        log30("TICK ERROR " .. tostring(err))
    end
end)

vise.on_unload(function(reason)
    if reason == "shutdown" then return end
    pcall(ux.removeDoorPrompt)
    pcall(ux.removeCallBlip)
    if ux.garageBlip then pcall(function() GUI.remove_blip(ux.garageBlip) end) end
    endFilm("unload")
    local n = 0
    for _, id in ipairs(order) do
        local c = cars[id]
        local ok,allowed=pcall(controlled,c)
        if ok and allowed then
            pcall(apply_show, c.handle, true)
            if reason ~= "reload" then
                -- reload：保持冻结，等新版本按槽位复用；removed：解冻还原
                pcall(N30, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", c.handle, false)
            end
            n = n + 1
        end
    end
    pcall(Slots.use_store, nil)
    if n > 0 then pcall(log30, string.format("UNLOAD reason=%s restored=%d", tostring(reason), n)) end
end)

G30.run = run
G30.cars = cars
G30.tick = tick30
G30._gate_fn = gate_fn
return G30
