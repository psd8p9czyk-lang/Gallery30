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
s='\n'.join(line.rstrip() for line in s.splitlines() if not line.lstrip().startswith('--') and line.strip())+'\n'
s='''-- Gallery 30 2.6 | VODKA shared installation | no external bootstrap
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
