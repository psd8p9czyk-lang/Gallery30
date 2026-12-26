from pathlib import Path
import json,sys,subprocess
src=Path(__file__).parent
w=src.parent
d=Path((w.parents[1]/'EliteMotors/v03/bankcheck/call-backup.txt').read_text(encoding='utf-8-sig').strip())
db=json.loads((d/'gallery30_play.json').read_text('utf-8-sig'))
g=(w/'package/scripts/gallery30_play.luau').read_text('utf-8-sig')
ph=(w/'package/scripts/gallery30_phone.luau').read_text('utf-8-sig')
def piece(a,b):return g[g.index(a):g.index(b,g.index(a))]
def lua(x):
 if isinstance(x,dict):return '{'+','.join('['+lua(k)+']='+lua(v) for k,v in x.items())+'}'
 if isinstance(x,list):return '{'+','.join(lua(v) for v in x)+'}'
 return 'nil' if x==None else json.dumps(x,ensure_ascii=False)
code='local vise={log=print}\n'+g[:g.index('local G30 =')]+'\nlocal db='+lua(db)+'''
local order={"L01","R01","L02","R02"}
local claims,cars,alive,occupied={},{},{},{}
local ctx={records={},writable=true}
local run={online=true,phase="away",occupied=4,now=1,blocked=0,failed=0,entry=1}
local G30={CFG={any_radius=2}}
local loanKey,legacyLoanKey,depositKey=Slots.LOAN_KEY,Slots.LEGACY_LOAN_KEY,Slots.DEPOSIT_KEY
local FLOOR=Slots.FLOOR_Z
local function read(k) return Slots.copy(db[k]) end
Slots.store={get=read}
for i,id in ipairs(order) do
 local r=read(Slots.slot_key(id))
 assert(Slots.validate_record(r),id)
 ctx.records[id]=r
 cars[id]={id=id,rec=r,def=Slots.BY_ID[id],handle=i,state="ready",exp=Slots.expand(r,id)}
 claims[r.rid]={id=id,h=i};alive[i]=i==4
end
local r=cars.R02.rec
assert(db["elite:ledger1"].receipts[1].rid==r.rid and r.name=="riata")
local function live30(h)return alive[h]==true end
local function N30(name,sig,h) assert(name=="ENTITY::DOES_ENTITY_EXIST");return alive[h] end
local function near30(x,y) for k,v in pairs(cars) do if v.def.x==x and v.def.y==y then return occupied[k] end end end
local function safe_entity(c,h)return live30(h) and not c.moved end
local function mark_failed(c,why)print(c.id,why);c.state="failed";run.failed+=1 end
local function dims_minz(model)for _,c in pairs(cars) do if c.rec.model==model then return -c.rec.fit.rest end end end
local function set_hud()end
local function progress_log()end
local function log30(s)print(s)end
local function finish_load()run.phase="away"end
local play,film,dep,pending={state="idle"},{},nil,nil
local dispatchStatus="idle"
local Club={canSwap=function()return false end,open=function()return true end,info=function()return {} end,left=function()return 0 end}
V.spawn=function(e,x,y,z)assert(e and x and y and z);return {done=false}end
'''+piece("local function owned(c,h,allowDriverPed)","local function begin_settle")+piece('local function loan_outstanding()','local function free_slot()')+piece('function G30.watchDisplays','local function tick30(')+piece('local function fleet(action','local function sendToGate(')+'''
local S={}
local function word(s)return s end
'''+ph[ph.index('local function reason_for'):ph.index('local function apply_list')]+'''
assert(not G30.watchDisplays(false))
run.now+=1
run.checkIndex=0
assert(G30.watchDisplays(false))
assert(fleet("list").status=="preparing")
prepare_batch();prepare_batch()
assert(run.spawn==3 and run.reuse==1 and run.failed==0)
for i=1,3 do local c=cars[order[i]];claims[c.rec.rid]={id=c.id,h=i} end
occupied.L01=98;alive[2]=true;cars.R01.moved=true;alive[3]=nil
start_load();prepare_batch();prepare_batch()
assert(run.failed==3 and run.reuse==1 and run.spawn==0)
assert(claims[cars.L01.rec.rid].h==1)
run.phase="away";cars.R02.state="ready";run.ready=1
local res=fleet("list")
assert(res.canCall and #res.items==4)
for _,it in ipairs(res.items) do
 if it.id=="R02" then assert(reason_for(res,it)==nil)
 else assert(reason_for(res,it)=="车辆未就绪") end
end
local function request()return fleet("request","R02",r.rid,r.chk) end
assert(fleet("request","L01",cars.L01.rec.rid,cars.L01.rec.chk)=="changed")
ctx.tx={};assert(request()=="busy");ctx.tx=nil
run.blocked=1;assert(request()=="busy");run.blocked=0
db[loanKey]={};assert(request()=="busy");db[loanKey]=nil
run.recovery={};assert(request()=="recovery");run.recovery=nil
local saved=db[Slots.slot_key("R02")];db[Slots.slot_key("R02")]=nil
assert(request()=="changed");db[Slots.slot_key("R02")]=saved
assert(request()=="queued" and request()=="busy")
assert(pending.id=="R02" and pending.rid==r.rid)
print("PASS real 4-slot snapshot / respawn missing / reuse R02 / foreign, moved, unknown guarded / partial dispatch / no duplicates")
'''
test=w/'check/dispatch.luau';test.write_text(code,encoding='utf-8')
subprocess.run([Path(sys.argv[1])/'luau.exe',test],check=True)

