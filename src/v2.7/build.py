from pathlib import Path
from shutil import copytree
import re,hashlib,zipfile
w=Path(__file__).resolve().parent
base=w.parent/'dist257/pack/Gallery30'
out=w/'payload'
scr=out/'scripts'
lib=scr/'lib'
lib.mkdir(parents=True,exist_ok=True)
def read(f): return f.read_text(encoding='utf-8-sig')
def write(f,t): f.write_text(t,encoding='utf-8',newline='\n')
def module(k): return read(base/'modules'/(k+'.luau'))
copytree(base/'runtime/mods/stream/addon',out/'mods/stream/Gallery30',dirs_exist_ok=True)
copytree(base/'runtime/scripts',scr,dirs_exist_ok=True)
for k in ('cut','scene'): write(lib/('gallery30_'+k+'.luau'),read(w/(k+'.luau')))
s=module('play240')
def omit(a,b,repl=''):
    global s
    start=s.index(a);end=s.index(b,start)
    s=s[:start]+repl+s[end:]
def rep(a,b):
    global s
    assert s.count(a)==1,(a,s.count(a))
    s=s.replace(a,b)
omit('--[[','local Slots = {}')
omit('local function make_mock()','local G30 = {}')
omit('local testmode = false','local function tick30(dt)')
rep('    if testmode then testTick(p, dt or 0.016) end','')
omit('local function flag()','local function beginFilm(name)','''local function coveredNow()
    if not film.name then return false end
    if film.confirmed then return true end
    if not film.failed and (film.frames or 0)>=3 and film.t>=.18 then
        film.confirmed=true
        vise.log("[G260] cut cover submitted")
        return true
    end
    return false
end
''')
rep('clear=not flag(),','')
rep('    film={}\nend','    G30.cut.clear(film)\n    film={}\nend')
rep('    film.t+=math.max(dt or .016,0)','    film.t+=math.max(dt or .016,0)\n    G30.cut.frame(film,dt)')
omit('local function drawFilm()','local function streamed(h)')
omit('if type(vise.ui) == "table" and type(vise.ui.on_hud)', 'vise.on_tick(function(dt)')
rep('local G30 = {}','''local G30 = {scene=require("gallery30_scene"),cut=require("gallery30_cut")}''')
rep('    g.cut=film.name~=nil;', '    g.online=run.online==true and not run.error\n    g.cut=film.name~=nil;')
rep('    updateFilm(dt)\n    if run.error or not vise.native.available() then return end','    if run.error or not vise.native.available() then return end\n    updateFilm(dt)')
rep('    Club.tick(inside)','''    if run.phase=="boot" then
        do_boot()
        return
    end
    if run.phase=="fitfix" then fitfix_step();return end
    if run.error then return end
    run.online=true
    Club.tick(inside)
    if run.recovery then return end
    if not film.name and not pending and not dep and play.state=="idle" then
        if not G30.scene.ready(dt,p,px,py,pz) then return end
    end''')
omit('    if run.phase == "boot" then\n        do_boot()', '    -- 进馆：idle')
rep('        if t>2.5 or v~=h or not solo(h,p) then','        if t>2.5 or v~=h or not solo(h,p) then\n            endFilm("cancel")')
rep('Gallery stopped. Restart lab for recovery','Gallery stopped. Restart VODKA for recovery')
rep('s.name:find("single20"', 's.name:find("gallery30_play"')
rep('    if not ctx or run.error or run.phase=="boot"', '    if not run.online or not ctx or run.error or run.phase=="boot"')
rep('    if Club.busy or Club.error then','    if not run.online or run.error or Club.busy or Club.error then')
rep('local pending=nil','')
rep('local dep = nil','local dep,pending = nil,nil')
rep('local function read(k) return N30("CLOCK::GET_CLOCK_"..k,"->i32") end','local function read(k) return N30(k,"->i32") end')
rep('read("YEAR"),read("MONTH")+1,read("DAY_OF_MONTH")','read("CLOCK::GET_CLOCK_YEAR"),read("CLOCK::GET_CLOCK_MONTH")+1,read("CLOCK::GET_CLOCK_DAY_OF_MONTH")')
rep('    if not run.online or run.error or Club.busy or Club.error then','    if not run.online or run.error or Club.busy or Club.error or not vise.native.resolve("VISE::_BANK_DEBIT") then')
rep('''    local ok,took=pcall(N30,"VISE::_BANK_DEBIT","i64->i64",cost)
    local result="review"
''','''    local ok,took=pcall(N30,"VISE::_BANK_DEBIT","i64->i64",cost)
    if not ok or type(took)~="number" or took<0 then
        if c then Club.save({paid=c.paid,start=c.start,late=c.late})
        else
            Slots.store.remove(Club.key)
            if Slots.store.get(Club.key)==nil then Club.c=nil end
        end
        Club.busy=false
        log30("BILL "..plan.." busy due="..cost.." err="..tostring(ok and took or took))
        return "busy"
    end
    local result="review"
''')
rep('vise.exports.provide("g30.fleet",fleet)','''local okf,errf=pcall(vise.exports.provide,"g30.fleet",fleet)
if not okf then run.error="export_fleet";log30("WARN fleet export failed: "..tostring(errf)) end
if type(vise.ui)=="table" and type(vise.ui.on_hud)=="function" then
    local okh=pcall(vise.ui.on_hud,function()
        if film.name or not G30.CFG.hud then return end
        local h=G30._hud
        if type(h)~="table" or h.text==nil then return end
        vise.ui.draw_text(28,24,h.text,1,1,1,0.92)
        if h.sub~=nil then vise.ui.draw_text(28,46,h.sub,.80,.90,1,.86) end
    end)
    if not okh then log30("WARN on_hud unavailable; progress is log/export only") end
end''')
# 2026-12-24 hotfix: lights are state-dependent (DRL/interior change with engine/door/seat).
# Treat light mismatches as soft verification notes so stored cars can be checked out and called.
rep('''                if type(g) ~= "table" or (not autoHead and (g.on == true) ~= want) then
                    bad(string.format("lights.%s got=%s want=%s", sg.name, tostring(g and g.on), tostring(want)))
                end''','''                if type(g) ~= "table" or (not autoHead and (g.on == true) ~= want) then
                    _soft(string.format("lights.%s got=%s want=%s", sg.name, tostring(g and g.on), tostring(want)))
                end''')
rep('''    for _, g in ipairs(saved.lights.groups) do
        if g.name == "headlights" or g.name == "brake" or g.name == "indicator_left" or g.name == "indicator_right" then
            g.on = false; g.flag = false
        end
    end''','''    for _, g in ipairs(saved.lights.groups) do
        if g.name == "headlights" or g.name == "fullbeam" or g.name == "aux_drl" or g.name == "interior" or g.name == "brake" or g.name == "indicator_left" or g.name == "indicator_right" then
            g.on = false; g.flag = false
        end
    end''')
rep('''        for _,g in ipairs(saved.lights.groups) do
            if g.name=="headlights" or g.name=="brake" or g.name=="indicator_left" or g.name=="indicator_right" then
                g.on=false
                g.flag=false
            end
        end''','''        for _,g in ipairs(saved.lights.groups) do
            if g.name=="headlights" or g.name=="fullbeam" or g.name=="aux_drl" or g.name=="interior" or g.name=="brake" or g.name=="indicator_left" or g.name=="indicator_right" then
                g.on=false
                g.flag=false
            end
        end''')
# 2026-12-24 hotfix: full visual repair on return (dents, broken doors/windows, part damage).
# This runs while the car is parked/hidden in its bay; existing health/dirt/tyre steps follow.
rep('''function Club.repair(h)
    local function apply(k,sig,...)''','''function Club.repair(h)
    local okfix,fixerr=pcall(N30,"VEHICLE::SET_VEHICLE_FIXED","h->",h)
    if not okfix then log30("SERVICE full repair failed "..tostring(fixerr)) end
    pcall(N30,"VEHICLE::_RESET_ALL_VEHICLE_DIRT","h->",h)
    local function apply(k,sig,...)''')
# 2026-12-24 hotfix 2: 手机 GALLERY 的“馆外”徽标在叫车送达/取车途中也要正确显示。
# 之前只有 play.state=="out" 才 out=true，delivery/ground/pickup/prepare/move/seat/place 时仍显示馆内。
rep('local outside=play.c and play.c.id==k and play.state=="out"','local outside=play.c and play.c.id==k and (play.state=="out" or play.state=="delivery" or play.state=="ground" or play.state=="pickup" or play.state=="prepare" or play.state=="move" or play.state=="seat" or play.state=="place" or play.state=="exitSeat" or play.state=="coverPark")')
# 2026-12-24 hotfix 3: clean up stray duplicate L01 cars (observed at the gate after manual exit).
# The duplicate is a second real entity, same model, not frozen; keep the tracked car and delete extras
# near the gate on exit, and any untracked copies around gate/player at boot.
rep('''local function find_same_outside(model, last)''','''local function sweep_strays(model, keep, cx, cy, cz, radius, label)
    local seen, n = {}, 0
    local reach = (radius + 8) * (radius + 8)
    for ox = -radius, radius, 5 do
        for oy = -radius, radius, 5 do
            -- The duplicate was observed hovering above the gate (z ~= 3.0 while the real car is ~1.6).
            -- GET_CLOSEST_VEHICLE returns only ONE vehicle, so sample several heights: at the ground
            -- the real (kept) car wins every query and the overlapping stray is never returned.
            for zi = 0, 1 do
                local ok, h = pcall(N30, "VEHICLE::GET_CLOSEST_VEHICLE", "v3,f32,u64,i32->h", cx + ox, cy + oy, cz + zi * 1.5, 8, 0, 70)
                if ok and live30(h) and h ~= keep and not seen[h] and same_model(model30(h), model) then
                    seen[h] = true
                    local hx, hy, hz = pos30(h)
                    if hx and ((hx - cx) ^ 2 + (hy - cy) ^ 2) <= reach then
                        pcall(N30, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
                        local b = buffer.create(16)
                        buffer.writestring(b, 0, h, 16)
                        local okd = pcall(N30, "VEHICLE::DELETE_VEHICLE", "buf->", b)
                        n = n + 1
                        log30(string.format("STRAY delete label=%s ok=%s pos=%.1f,%.1f,%.1f", label, tostring(okd), hx or 0, hy or 0, hz or 0))
                    end
                end
            end
        end
    end
    if n > 0 then log30("STRAY swept n=" .. n .. " label=" .. label) end
    return n
end
local function cleanup_out_strays(c)
    if not c or not c.handle then return end
    -- radius is a multiple of 5 so the grid includes an exact point at the gate/drop centre
    -- one sweep is enough: the gate centre is only ~6 m from the drop centre, inside radius 15+8
    sweep_strays(c.rec.model, c.handle, dx, dy, gz, 15, "out-area")
end
local function find_same_outside(model, last)''')
rep('''            hide_all()
            run.phase="away"
            state("out")
        end''','''            hide_all()
            run.phase="away"
            state("out")
            pcall(cleanup_out_strays,c)
        end''')
# 2026-12-24 hotfix 4: the out-state sweep fires only after the player starts driving, so a boot/save
# leftover L01 was still visible at the gate until then. Sweep earlier too: on request (before EXIT),
# right after place30 at the gate, and once a few seconds after boot when save-world vehicles exist.
rep('''    play.c=c
    state("request")
    N30("STREAMING::REQUEST_COLLISION_AT_COORD","v3->",dx,dy,gz)''','''    play.c=c
    state("request")
    pcall(cleanup_out_strays,c)
    N30("STREAMING::REQUEST_COLLISION_AT_COORD","v3->",dx,dy,gz)''')
rep('''        place30(h,{x=dx,y=dy,hd=(gh+math.pi)%(2*math.pi)},gz+.35)
        N30("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY","h,b,i32,b->b",h,true,0,true)
    elseif s=="place" and t>.35 then''','''        place30(h,{x=dx,y=dy,hd=(gh+math.pi)%(2*math.pi)},gz+.35)
        N30("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY","h,b,i32,b->b",h,true,0,true)
        pcall(cleanup_out_strays,c)
    elseif s=="place" and t>.35 then''')
# 2026-12-24 hotfix 6: remove boot-time / per-tick vertical sweeps that caused native faults.
# Keep the vertical two-layer scan only around the EXIT states (request / place / departure / out),
# where the candidate set is known (all same-model, not the kept car; no seat-loop native queries).
rep('''    releaseFilm()
    if film.name then return end
    N30("ENTITY::SET_ENTITY_VELOCITY","h,v3->",h,0,0,0)''','''    releaseFilm()
    if film.name then return end
    pcall(cleanup_out_strays,c)
    N30("ENTITY::SET_ENTITY_VELOCITY","h,v3->",h,0,0,0)''')
# after unfreeze (kept from hotfix5)
rep('''    N30("ENTITY::SET_ENTITY_VELOCITY","h,v3->",h,0,0,0)
    N30("ENTITY::FREEZE_ENTITY_POSITION","h,b->",h,false)
    play.x,play.y=x,y
    state("move")''','''    N30("ENTITY::SET_ENTITY_VELOCITY","h,v3->",h,0,0,0)
    N30("ENTITY::FREEZE_ENTITY_POSITION","h,b->",h,false)
    pcall(cleanup_out_strays,c)
    play.x,play.y=x,y
    state("move")''')
# 2026-12-25 hotfix 8: if the checked-out car is sold (game marks it stolen) or disappears, stop
# treating it as an active out-car: clear the loan record, reset play, so the phone no longer lists it
# and the gallery door can be used on foot again.
rep('''    local h=c.handle
    local q=claims[c.rec.rid]
    if not q or q.h~=h or q.id~=c.id or not live30(h) or not same_model(model30(h),c.rec.model) then
        error("lost vehicle; restart to recover")
    end''','''    local h=c.handle
    if s=="out" and (not live30(h) or not same_model(model30(h),c.rec.model)) then
        clear_loan_keys()
        log30("SOLD/LOST "..c.id.." vehicle gone; loan cleared, slot empty")
        resetPlay()
        notice("Vehicle gone - removed from gallery")
        return true
    end
    local q=claims[c.rec.rid]
    if not q or q.h~=h or q.id~=c.id or not live30(h) or not same_model(model30(h),c.rec.model) then
        error("lost vehicle; restart to recover")
    end''')
rep('''    if s=="out" or s=="undo" then endFilm("cancel") end
    if s=="out" then dispatchStatus="outside" end''','''    if s=="out" or s=="undo" then endFilm("cancel") end
    if s=="out" then dispatchStatus="outside"; play.outStolen=nil; play.soldAt=nil; play.outLateSweep=nil end''')
rep('''    elseif s=="out" then
        local d=math.sqrt(dist2(x,y,gx,gy))
        local bx,by=buffer.create(16),buffer.create(16)''','''    elseif s=="out" then
        local st=N30("VEHICLE::IS_VEHICLE_STOLEN","h->b",h)==true
        if play.outStolen==nil then play.outStolen=st; log30("OUT stolen0="..tostring(st)) end
        local farcar=dist2(px,py,x,y)>45^2
        local fargate=dist2(x,y,gx,gy)>45^2
        local sold=st and (play.outStolen==false or (v~=h and farcar and fargate))
        if sold then
            play.soldAt=play.soldAt or run.now
            if run.now-play.soldAt>=1.5 then
                clear_loan_keys()
                log30(string.format("SOLD %s detected; loan cleared, slot empty (stolen0=%s, carDist=%.0f)", c.id, tostring(play.outStolen), math.sqrt(dist2(px,py,x,y))))
                resetPlay()
                notice("Vehicle sold - removed from gallery")
                return true
            end
            return true
        else play.soldAt=nil end
        if not play.outLateSweep and t >= 0.6 and t < 6 then
            play.outLateSweep = true
            pcall(sweep_strays, c.rec.model, c.handle, x, y, z, 18, "out-late")
        end
        local d=math.sqrt(dist2(x,y,gx,gy))
        local bx,by=buffer.create(16),buffer.create(16)''')
# 2026-12-25 hotfix 9: strip the vehicle tracker mod on gallery registration / return and clear
# stolen/wanted/alarm ownership state; also poll for the delayed duplicate every 0.5 s while out.
rep('''local function begin_deposit_tx(d, p)''','''local TRACKER_SLOT_HASH=0x8C570222
local TRACKER_ITEM_HASHES={0x8BC8BE8D,0x3A402C7E,0xBCD8A25F,0x2147F71C,0x6CFDDD3E}
local function strip_vehicle_tracker(h)
    if not live30(h) then return 0 end
    local ok,cur=pcall(N30,"VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE","h,u32->u32",h,TRACKER_SLOT_HASH)
    local targets={TRACKER_SLOT_HASH}
    if ok and type(cur)=="number" and cur>0 and cur~=0xFFFFFFFF then targets[#targets+1]=cur end
    for _,x in ipairs(TRACKER_ITEM_HASHES) do targets[#targets+1]=x end
    for _,x in ipairs(targets) do pcall(N30,"VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE","h,u32->",h,x) end
    local ok2,after=pcall(N30,"VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE","h,u32->u32",h,TRACKER_SLOT_HASH)
    local remain=(ok2 and type(after)=="number" and after>0 and after~=0xFFFFFFFF)
    pcall(N30,"VEHICLE::SET_VEHICLE_HAS_BEEN_OWNED_BY_PLAYER","h,b->",h,true)
    pcall(N30,"VEHICLE::SET_VEHICLE_IS_STOLEN","h,b->",h,false)
    pcall(N30,"VEHICLE::SET_VEHICLE_IS_WANTED","h,b->",h,false)
    pcall(N30,"VEHICLE::SET_VEHICLE_ALARM","h,b->",h,false)
    pcall(N30,"VEHICLE::_SET_VEHICLE_ALARM_TIME","h,i32->",h,0)
    if remain then log30("TRACKER still present slot="..tostring(after)) else log30("TRACKER stripped slot="..tostring(cur).." owned=1 stolen=0") end
    return remain and 0 or 1
end
local function begin_deposit_tx(d, p)''')
rep('''    if not (ox and oy and oz) then deposit_notice("存车失败：读不到车辆位置"); dep = nil; return end
    local saved, why = sanitized_capture(h)''','''    if not (ox and oy and oz) then deposit_notice("存车失败：读不到车辆位置"); dep = nil; return end
    strip_vehicle_tracker(h)
    local saved, why = sanitized_capture(h)''')
rep('''    if not q or q.h~=h or q.id~=c.id or not same_model(model30(h),c.rec.model) or near30(c.def.x,c.def.y,FLOOR+.8,2,0) then return false end
    local saved=sanitized_capture(h)''','''    if not q or q.h~=h or q.id~=c.id or not same_model(model30(h),c.rec.model) or near30(c.def.x,c.def.y,FLOOR+.8,2,0) then return false end
    strip_vehicle_tracker(h)
    local saved=sanitized_capture(h)''')
rep('''        if near30(c.def.x,c.def.y,FLOOR+.8,2,0) then resumeOutside("Bay blocked") return true end
        local saved=V.capture(h)''','''        if near30(c.def.x,c.def.y,FLOOR+.8,2,0) then resumeOutside("Bay blocked") return true end
        strip_vehicle_tracker(h)
        local saved=V.capture(h)''')
# 2026-12-25 hotfix 11: per user clarification, do NOT strip the tracker just by arriving at the
# registration station. Strip only when the player presses/holds the registration key (q is created),
# and give the slot mutation time to settle before the snapshot; if it is still not clear, abort and
# ask for one more press rather than writing a tracker-bearing record.
rep('''        if not q or q.source~=src or q.slot~=Club.slot then
            q={source=src,slot=Club.slot,model=model30(h),since=run.now}
            Club.press=q
        end''','''        if not q or q.source~=src or q.slot~=Club.slot then
            q={source=src,slot=Club.slot,model=model30(h),since=run.now}
            Club.press=q
            strip_vehicle_tracker(h)
        end''')
rep('''    strip_vehicle_tracker(h)
    local saved, why = sanitized_capture(h)''','''    strip_vehicle_tracker(h)
    local okc,cur=pcall(N30,"VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE","h,u32->u32",h,TRACKER_SLOT_HASH)
    if okc and type(cur)=="number" and cur>0 and cur~=0xFFFFFFFF then
        log30("DEPOSIT wait tracker removal slot="..tostring(cur))
        notice("追踪器仍在移除中，请松开后再按一次登记")
        dep=nil
        return
    end
    local saved, why = sanitized_capture(h)''')
rep('''        N30("ENTITY::FREEZE_ENTITY_POSITION","h,b->",h,true)
        N30("VEHICLE::SET_VEHICLE_ENGINE_ON","h,b,b,b->",h,false,true,false)
        beginFilm("REVEAL")
        state("coverPark")''','''        N30("ENTITY::FREEZE_ENTITY_POSITION","h,b->",h,true)
        N30("VEHICLE::SET_VEHICLE_ENGINE_ON","h,b,b,b->",h,false,true,false)
        strip_vehicle_tracker(h)
        beginFilm("REVEAL")
        state("coverPark")''')
# 2026-12-25 hotfix 13: allow the VIP registration row at every paint/auto shop on the map.
# Coordinates come from VISE world_poi_catalog.hpp -> poi_cat_pay_n_spray (Pay 'n' Spray & Auto Shops, 32 entries).
rep('''function Club.shopTick(p,x,y,z,D)''','''local VIP_SHOPS={
    {name="Capri Classic",x=-6633.10,y=-133.90,z=7.00},
    {name="Coastal Auto Care",x=-3092.30,y=-6616.10,z=2.40},
    {name="Euroform Automotive",x=-1151.40,y=-126.50,z=3.50},
    {name="Ledford Motorcycle Workshop",x=-5520.90,y=6951.80,z=6.00},
    {name="Lowballers Customs",x=-2243.80,y=287.40,z=4.70},
    {name="Mud Club Auto Repair",x=-3959.20,y=5004.60,z=18.40},
    {name="One-Eyed Willie's Auto Shop",x=-1850.20,y=5649.40,z=28.70},
    {name="Pay 'n' Spray - Ambrosia",x=-2703.90,y=4013.30,z=24.80},
    {name="Pay 'n' Spray - Balsero",x=-1828.90,y=357.10,z=3.40},
    {name="Pay 'n' Spray - Downtown",x=-632.40,y=-252.90,z=3.00},
    {name="Pay 'n' Spray - Grassrivers",x=-6302.80,y=-665.80,z=8.60},
    {name="Pay 'n' Spray - Grayson",x=-5746.90,y=6637.10,z=14.70},
    {name="Pay 'n' Spray - Hamlet",x=-2965.90,y=-3442.30,z=9.00},
    {name="Pay 'n' Spray - Key Lento",x=-2479.00,y=-6044.70,z=3.10},
    {name="Pay 'n' Spray - La Perle",x=-1134.30,y=1208.30,z=6.70},
    {name="Pay 'n' Spray - Millport",x=-1077.50,y=6522.10,z=28.70},
    {name="Pay 'n' Spray - Ocean Beach",x=1823.70,y=917.30,z=3.90},
    {name="Pay 'n' Spray - Port Gellhorn",x=-6584.70,y=3905.20,z=0.00},
    {name="Pay 'n' Spray - Salton",x=-1572.70,y=-1630.20,z=3.70},
    {name="Pay 'n' Spray - Southwind",x=-6428.30,y=-6280.70,z=3.20},
    {name="Pay 'n' Spray - Stockyard",x=-443.70,y=1766.10,z=3.10},
    {name="Pay 'n' Spray - Waning Sands",x=313.10,y=3752.30,z=10.00},
    {name="Pay 'n' Spray - Washington Beach",x=1488.30,y=2146.10,z=5.50},
    {name="Pay 'n' Spray - Watson Bay",x=-4980.50,y=-3443.70,z=4.50},
    {name="Pay 'n' Spray - Waxman Island",x=135.00,y=289.90,z=2.90},
    {name="Pay 'n' Spray - West Vice-Dale County",x=-4206.40,y=-264.90,z=11.10},
    {name="Rideout Customs",x=-872.30,y=975.00,z=4.80},
    {name="Stockyard Speedshop",x=-250.40,y=1957.70,z=3.50},
    {name="Vice Auto Customs",x=-1611.90,y=390.00,z=6.80},
    {name="Vice Vinyl",x=-398.70,y=1686.50,z=10.30},
    {name="Wasteland Off-Road",x=-6291.90,y=4226.60,z=24.00},
    {name="Whisler Motorsport",x=-6407.60,y=2615.10,z=17.10},
}
local VIP_SHOP_R2=35*35
local VIP_SHOP_DZ=12
local function find_vip_shop(x,y,z)
    for i=1,#VIP_SHOPS do
        local s=VIP_SHOPS[i]
        if (x-s.x)^2+(y-s.y)^2<=VIP_SHOP_R2 and math.abs(z-s.z)<=VIP_SHOP_DZ then return s end
    end
end
function Club.shopTick(p,x,y,z,D)''')
rep('''    if not h or not D or dist2(x,y,-440.91,1750.46)>2.25 or math.abs(z-3.21)>=1.5 or speed30(h)>.35 then
        Club.station=nil;Club.press=nil;return
    end''','''    local shop=find_vip_shop(x,y,z)
    if not h or not D or not shop or speed30(h)>.35 then
        Club.station=nil;Club.press=nil;return
    end''')
rep('''    if Club.station~=h then
        Club.station=h;Club.arrival=run.now;Club.hide=false;Club.check=0;Club.press=nil
        Club.lock=src~=nil;Club.device=nil
    end''','''    if Club.station~=h then
        Club.station=h;Club.shop=shop.name;Club.arrival=run.now;Club.hide=false;Club.check=0;Club.press=nil
        Club.lock=src~=nil;Club.device=nil
        log30(string.format("VIP station shop=%s pos=%.1f,%.1f,%.1f",tostring(shop.name),x,y,z))
    end''')
rep('notice("请在喷漆室选择登记至展览馆")','notice("请在喷漆店/改装店选择登记至展览馆")')
rep('Club.open() and "请先到喷漆室选择登记至展览馆"','Club.open() and "请先到任意喷漆店/改装店选择登记至展览馆"')
# 2026-12-25 hotfix 14: allow registering the next car while a previous loan car is still out.
# When the player stops another car at a VIP paint shop, show the normal register row with a warning;
# on confirm, commit the previous loan record into its old slot, delete the abandoned outside entity,
# then continue registering the new car. One out car at a time is preserved.
rep('''local function sorted_order()
    local out = {}''','''local function free_slot_excluding(skip)
    for _, id in ipairs(Slots.ORDER) do
        if id~=skip and ctx.records[id]==nil and cars[id]==nil and Slots.store.get(Slots.slot_key(id))==nil then
            return id
        end
    end
    return nil
end
local function auto_return_old_loan(p)
    local old=play.c
    if play.state~="out" or not old or not old.handle then return false,"no_out_car" end
    if using(p)==old.handle then return false,"still_driving_old" end
    local l=Slots.store.get(loanKey)
    if type(l)~="table" or l.id~=old.id or l.rid~=old.rec.rid or not Slots.same_record(l.rec,old.rec) then return false,"loan_mismatch" end
    if ctx.records[old.id]~=nil or Slots.store.get(Slots.slot_key(old.id))~=nil then return false,"old_slot_busy" end
    local oh=old.handle
    if not live30(oh) then return false,"old_car_gone" end
    if N30("VEHICLE::IS_VEHICLE_STOLEN","h->b",oh)==true then return false,"old_car_stolen" end
    local ok,err=Slots.commit_park(ctx,old.id,old.rec,{now=Slots.now()})
    if not ok then return false,"commit:"..tostring(err) end
    local disk=Slots.store.get(Slots.slot_key(old.id))
    if not Slots.same_record(disk,old.rec) then return false,"readback_mismatch" end
    local okc,kl=clear_loan_keys()
    if not okc then recovery_fail("auto_return_loan_clear_failed",tostring(kl),{slot=old.id,rid=old.rec.rid}); return false,"loan_clear_failed" end
    claims[old.rec.rid]=nil
    old.handle=nil; old.state="pending"; old.errs={}; old.tries=0; old.job=nil; old.adopted=nil; old.settle_t=nil; old.verify_at=0; old.refitted=nil
    cars[old.id]=old
    local rebuilt={}
    for _,id in ipairs(Slots.ORDER) do if cars[id] then rebuilt[#rebuilt+1]=id end end
    order=rebuilt
    run.occupied=#order
    pcall(N30,"ENTITY::SET_ENTITY_AS_MISSION_ENTITY","h,b,b->",oh,true,true)
    local b=buffer.create(16); buffer.writestring(b,0,oh,16)
    local okd=pcall(N30,"VEHICLE::DELETE_VEHICLE","buf->",b)
    log30(string.format("AUTO-RETURN %s rid=%s stored; oldCarDeleted=%s occupied=%d",old.id,old.rec.rid,tostring(okd),run.occupied))
    return true,old.id
end
local function sorted_order()
    local out = {}''')
rep('''function Club.guard(p,h)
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
end''','''function Club.guard(p,h)
    local state=Club.status()
    if state~="owner" then return state end
    if not ctx or not ctx.writable or ctx.tx or run.phase~="away" or run.error or run.recovery or film.name or dep or pending then return "busy" end
    if play.state=="out" and play.c then
        if not h or not live30(h) or using(p)~=h or not solo(h,p) then return "driver" end
        local old=play.c
        if h==old.handle then return "stored" end
        local l=Slots.store.get(loanKey)
        if type(l)~="table" or l.id~=old.id or l.rid~=old.rec.rid or not Slots.same_record(l.rec,old.rec) then return "review" end
        if not old.handle or not live30(old.handle) then return "busy" end
        if N30("VEHICLE::IS_VEHICLE_STOLEN","h->b",old.handle)==true then return "busy" end
        if ctx.records[old.id]~=nil or Slots.store.get(Slots.slot_key(old.id))~=nil then return "review" end
        for _,c in pairs(cars) do if c.handle==h then return "stored" end end
        local ok,stored=pcall(N30,"PLAYER::_HAS_PLAYER_STORED_CURRENT_VEHICLE","b->b",false)
        if not ok or type(stored)~="boolean" then return "review" end
        if stored then return "stock" end
        local slot=free_slot_excluding(old.id)
        if not slot then return "full" end
        return "register",slot
    end
    if play.state~="idle" or loan_outstanding() then return "busy" end
    if not h or not live30(h) or using(p)~=h or not solo(h,p) then return "driver" end
    local slot=free_slot()
    if not slot then return "full" end
    for _,c in pairs(cars) do if c.handle==h then return "stored" end end
    local ok,stored=pcall(N30,"PLAYER::_HAS_PLAYER_STORED_CURRENT_VEHICLE","b->b",false)
    if not ok or type(stored)~="boolean" then return "review" end
    if stored then return "stock" end
    return "register",slot
end''')
rep('''    local h = d.h
    local ox, oy, oz = pos30(h)
    local oh = heading30(h)''','''    local autoReturned
    local h = d.h
    local ox, oy, oz = pos30(h)
    local oh = heading30(h)''')
rep('''        dep=nil
        return
    end
    local saved, why = sanitized_capture(h)''','''        dep=nil
        return
    end
    if play.state=="out" and play.c then
        local ok,oldid=auto_return_old_loan(p)
        if not ok then
            log30("AUTO-RETURN FAILED reason="..tostring(oldid))
            notice("上一辆馆外车未能自动归还，请先开回展馆归还")
            dep=nil
            return
        end
        autoReturned=oldid
        play.c=nil
        play.drop=nil
        state("idle")
    end
    local saved, why = sanitized_capture(h)''')
rep('''    log30("VIP registered outside "..c.id.." rid="..rec.rid)
    gameTip("已登记至展览馆 · "..c.id.." 已预留，您可继续驾驶",4)''','''    log30("VIP registered outside "..c.id.." rid="..rec.rid..(autoReturned and (" after-auto-return="..autoReturned) or ""))
    if autoReturned then
        gameTip("上一辆 "..autoReturned.." 已自动归还展馆 · "..c.id.." 已登记预留",4)
    else
        gameTip("已登记至展览馆 · "..c.id.." 已预留，您可继续驾驶",4)
    end''')
rep('''    if not inside and not covered and not film.name and not dep and play.state=="idle" and not pending then
        local ok,err=pcall(Club.shopTick,p,px,py,pz,ux.D)''','''    local canShop=play.state=="idle" or (play.state=="out" and play.c and using(p)~=play.c.handle)
    if not inside and not covered and not film.name and not dep and canShop and not pending then
        local ok,err=pcall(Club.shopTick,p,px,py,pz,ux.D)''')
rep('''    if Club.station~=h then
        Club.station=h;Club.shop=shop.name;Club.arrival=run.now;Club.hide=false;Club.check=0;Club.press=nil
        Club.lock=src~=nil;Club.device=nil
        log30(string.format("VIP station shop=%s pos=%.1f,%.1f,%.1f",tostring(shop.name),x,y,z))
    end''','''    if Club.station~=h then
        Club.station=h;Club.shop=shop.name;Club.arrival=run.now;Club.hide=false;Club.check=0;Club.press=nil
        Club.lock=src~=nil;Club.device=nil;Club.warned=nil
        log30(string.format("VIP station shop=%s pos=%.1f,%.1f,%.1f",tostring(shop.name),x,y,z))
    end''')
rep('''    if run.now>=Club.check then
        Club.rowKey,Club.slot=Club.guard(p,h);Club.check=run.now+.25
    end''','''    if run.now>=Club.check then
        Club.rowKey,Club.slot=Club.guard(p,h);Club.check=run.now+.25
        if Club.rowKey=="register" and play.state=="out" then
            if not Club.warned then
                Club.warned=true
                gameTip("已有一辆馆外车未归还 · 若继续登记将会被归还展馆",4)
                log30("VIP auto-return armed old="..tostring(play.c and play.c.id))
            end
        else
            Club.warned=nil
        end
    end''')
rep('''        if play.untilTime and run.now<play.untilTime then hint=play.note end
        set_hud(top,hint)''','''        if play.untilTime and run.now<play.untilTime then hint=play.note end
        if Club.station and Club.rowKey=="register" and v~=h and play.state=="out" then
            top="已有一辆馆外车未归还"
            hint="若继续登记，上一辆将被归还展馆"
        end
        set_hud(top,hint)''')
# 2026-12-25 hotfix 15: user parked at a nearby lot ("The Windward") ~26 m from the Waxman
# Island POI and the VIP row still showed. Shrink the POI match (35m -> 20m, z +-8) while keeping
# the original Stockyard exact bay (15.9m from its POI) covered.
rep('local VIP_SHOP_R2=35*35','local VIP_SHOP_R2=20*20')
rep('local VIP_SHOP_DZ=12','local VIP_SHOP_DZ=8')
# After a reload the outside loan car is spawned as stolen again (ownership flags are not in the
# record). That made the new out-state guard return vip_busy for the auto-return path. On the first
# out tick, clear that stale stolen flag so the car is owned/stealable-detected normally again.
rep('''    elseif s=="out" then
        local st=N30("VEHICLE::IS_VEHICLE_STOLEN","h->b",h)==true
        if play.outStolen==nil then play.outStolen=st; log30("OUT stolen0="..tostring(st)) end''','''    elseif s=="out" then
        local st=N30("VEHICLE::IS_VEHICLE_STOLEN","h->b",h)==true
        if play.outStolen==nil then
            if st then
                pcall(N30,"VEHICLE::SET_VEHICLE_IS_STOLEN","h,b->",h,false)
                pcall(N30,"VEHICLE::SET_VEHICLE_HAS_BEEN_OWNED_BY_PLAYER","h,b->",h,true)
                st=false
                log30("OUT re-own tracked car (stale stolen flag after reload)")
            end
            play.outStolen=st; log30("OUT stolen0="..tostring(st))
        end''')
# 2026-12-25 hotfix 16: probe showed 31 of 32 paint shop POIs are game interiors (the only 0 is
# Mud Club Auto Repair). Match the player's current interior ID instead of a 20m circle, so the VIP
# row only appears once the car is actually inside the shop. (PnS Downtown=537089, Stockyard=340737,
# Waxman Island=415745; The Windward parking spot has interior 0 and no longer triggers.)
rep('''local VIP_SHOP_R2=20*20
local VIP_SHOP_DZ=8
local function find_vip_shop(x,y,z)
    for i=1,#VIP_SHOPS do
        local s=VIP_SHOPS[i]
        if (x-s.x)^2+(y-s.y)^2<=VIP_SHOP_R2 and math.abs(z-s.z)<=VIP_SHOP_DZ then return s end
    end
end''','''local VIP_SHOP_INTERIORS={
    ["Capri Classic"]=548865,
    ["Coastal Auto Care"]=634369,
    ["Euroform Automotive"]=157953,
    ["Ledford Motorcycle Workshop"]=342017,
    ["Lowballers Customs"]=436225,
    ["Mud Club Auto Repair"]=0,
    ["One-Eyed Willie's Auto Shop"]=620545,
    ["Pay 'n' Spray - Ambrosia"]=619521,
    ["Pay 'n' Spray - Balsero"]=293633,
    ["Pay 'n' Spray - Downtown"]=537089,
    ["Pay 'n' Spray - Grassrivers"]=493825,
    ["Pay 'n' Spray - Grayson"]=600321,
    ["Pay 'n' Spray - Hamlet"]=187393,
    ["Pay 'n' Spray - Key Lento"]=148225,
    ["Pay 'n' Spray - La Perle"]=653569,
    ["Pay 'n' Spray - Millport"]=470017,
    ["Pay 'n' Spray - Ocean Beach"]=517889,
    ["Pay 'n' Spray - Port Gellhorn"]=497153,
    ["Pay 'n' Spray - Salton"]=269825,
    ["Pay 'n' Spray - Southwind"]=526593,
    ["Pay 'n' Spray - Stockyard"]=340737,
    ["Pay 'n' Spray - Waning Sands"]=98817,
    ["Pay 'n' Spray - Washington Beach"]=93953,
    ["Pay 'n' Spray - Watson Bay"]=51201,
    ["Pay 'n' Spray - Waxman Island"]=415745,
    ["Pay 'n' Spray - West Vice-Dale County"]=639233,
    ["Rideout Customs"]=51457,
    ["Stockyard Speedshop"]=193537,
    ["Vice Auto Customs"]=402433,
    ["Vice Vinyl"]=84993,
    ["Wasteland Off-Road"]=399873,
    ["Whisler Motorsport"]=608257,
}
for _,s in ipairs(VIP_SHOPS) do s.i=VIP_SHOP_INTERIORS[s.name] or 0 end
local function find_vip_shop(x,y,z)
    local ok,inside=pcall(N30,"INTERIOR::GET_INTERIOR_AT_COORDS","v3->i32",x,y,z)
    inside=(ok and type(inside)=="number") and inside or 0
    if inside~=0 then
        for i=1,#VIP_SHOPS do
            local s=VIP_SHOPS[i]
            if s.i==inside and (x-s.x)^2+(y-s.y)^2<=80*80 then return s end
        end
    end
    for i=1,#VIP_SHOPS do
        local s=VIP_SHOPS[i]
        if s.i==0 and (x-s.x)^2+(y-s.y)^2<=12*12 and math.abs(z-s.z)<=10 then return s end
    end
end''')
s='\n'.join(line.rstrip() for line in s.splitlines() if not line.lstrip().startswith('--') and line.strip())+'\n'
s='''-- Gallery 30 2.7 | VODKA shared installation | no external bootstrap
'''+s
write(scr/'gallery30_play.luau',s)
s=module('gallery230').split('if TESTING then\n    vise._test.tick')[0]
rep('local TESTING = type(vise._test) == "table"','local TESTING = false')
rep('for _, side in ipairs({ "RIGHT", "LEFT" }) do','for _, side in ipairs({ "ENTITY::_GET_ENTITY_ATTACHED_TO_PED_RIGHT_HAND", "ENTITY::_GET_ENTITY_ATTACHED_TO_PED_LEFT_HAND" }) do')
rep('call("ENTITY::_GET_ENTITY_ATTACHED_TO_PED_" .. side .. "_HAND", "h->h", ped)','call(side, "h->h", ped)')
rep('    local ok, err = pcall(tick, dt or 0.016)','''    if not TESTING and not active and not closing and not tile then
        if not vise.exports.has("g30.gate") then return end
        local valid,gate=pcall(vise.exports.call,"g30.gate")
        if not valid or type(gate)~="table" or not gate.online then return end
    end
    local ok, err = pcall(tick, dt or 0.016)''')
write(scr/'gallery30_phone.luau',s)
s=module('studio')
rep('vise.native.call("CLOCK::GET_CLOCK_"..name,"->i32")','vise.native.call(name,"->i32")')
rep('read("HOURS"),read("MINUTES"),read("SECONDS")','read("CLOCK::GET_CLOCK_HOURS"),read("CLOCK::GET_CLOCK_MINUTES"),read("CLOCK::GET_CLOCK_SECONDS")')
rep(' if vise.input.just_pressed("F8") then elapsed=0;stage=0 end','')
omit('  if ready then\n   local valid,intro=', ' end\n if not inside')
rep(' if not vise.native.available() then return end',' if not vise.native.available() then return end\n if not vise.exports.has("g30.gate") then set(false);return end')
write(scr/'gallery30_lights.luau',s)
files=sorted(f for f in out.rglob('*') if f.is_file())
def digest(f):return hashlib.sha256(f.read_bytes()).hexdigest().upper()
for f in files:
    if f.suffix=='.luau':
        print(f.name,f.stat().st_size)
        assert f.stat().st_size<262144
    assert f.suffix in ('.luau','.png','.jpg','.wav','.ztyp','.zdr')
for suffix,n in [('.luau',5),('.zdr',57),('.ztyp',57),('.jpg',384)]: assert sum(f.suffix==suffix for f in files)==n
write(w/'files.sha256',''.join(digest(f)+'  '+f.relative_to(out).as_posix()+'\n' for f in files))
with zipfile.ZipFile(w/'Gallery30-Manual.zip','w',zipfile.ZIP_DEFLATED,compresslevel=3) as z:
    for f in files: z.write(f,f.relative_to(out))
    for f in ['files.sha256','README.txt']:
        if (w/f).exists(): z.write(w/f,'Gallery30-Docs/'+f)
print('payload',len(files))
