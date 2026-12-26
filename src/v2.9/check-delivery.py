from pathlib import Path
import json,subprocess,sys
w=Path(__file__).resolve().parents[1]
d=Path((w.parents[1]/'EliteMotors/v03/bankcheck/delivery-backup.txt').read_text(encoding='utf-8-sig').strip())
db=json.loads((d/'closed.json').read_text(encoding='utf-8-sig'))
g=(w/'package/scripts/gallery30_play.luau').read_text(encoding='utf-8-sig')
def piece(a,b):return g[g.index(a):g.index(b,g.index(a))]
def lua(x):
 if isinstance(x,dict):return '{'+','.join('['+lua(k)+']='+lua(v) for k,v in x.items())+'}'
 if isinstance(x,list):return '{'+','.join(lua(v) for v in x)+'}'
 return 'nil' if x==None else json.dumps(x,ensure_ascii=False)
code='local vise={log=print,input={just_pressed=function()return false end}}\n'+g[:g.index('local G30 =')]+'\nlocal db='+lua(db)+'''
local G30,run,claims,cars,order,play,Club,film,ux={},{now=0,ready=5,occupied=5},{},{},{},{},{},{},{}
local ctx={writable=true,records={},holds={},occupied=4}
local function read(k) return Slots.copy(db[k]) end
local failWrite=false
Slots.store={get=read,set=function(k,val)if failWrite then return false end;db[k]=Slots.copy(val);return true end,remove=function(k)db[k]=nil;return true end}
vise.storage=Slots.store
local function log30(s)print(s)end
local function find_same_outside()return nil end
local function endFilm()end
local function controlled()return true end
local function streamed()return true end
local function clearDrop()return true end
local function place30()end
local function apply_show()end
local function gameTip()end
local function observe()end
local function set_hud()end
local function model30()return play.c.rec.model end
local function same_model(a,b)return a==b end
local lastAlive=true
local function live30(h)return lastAlive and h==1 end
local driver,stolen,part,freeze=false,true,0x3A402C7E,true
local function using()if driver then return 1 end end
local function solo(h,p)return (driver and p==2) or (not driver and p==nil)end
local gx,gy,gz=4000,4000,100
local carx=10
local function pos30()return carx,10,1 end
local function dist2(x,y,a,b)return (x-a)^2+(y-b)^2 end
local function N30(k,_,h,x)
 if k=="VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE" then return part end
 if k=="VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE" and part==x then part=0 end
 if k=="VEHICLE::SET_VEHICLE_IS_STOLEN" then stolen=x end
 if k=="VEHICLE::IS_VEHICLE_STOLEN" then return stolen end
 if k=="ENTITY::FREEZE_ENTITY_POSITION" then freeze=x end
 return k=="VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY"
end
'''+piece('local loanKey=Slots.LOAN_KEY','local function closest_same_model')+piece('local function recoverLoan()','local scanIndex =')+piece('local dispatchStatus="idle"','local function notice(')+piece('local function loan_outstanding()','local function free_slot()')
code+=piece('local TRACKER_SLOT_HASH','    return remain and 0 or 1')+'    return remain and 0 or 1\nend\n'+piece('function G30.prepareGalleryCar','local function beginDrive')+piece('function G30.roadHandover','local samples={}')+piece('local function driveTick','-- Recheck one display')+'''
assert(db[loanKey].id=="L03")
assert(recoverLoan() and db[loanKey]==nil)
for i,id in ipairs({"R02","L03","L01","R01","L02"}) do
 local r=read(Slots.slot_key(id))
 assert(Slots.validate_record(r),id)
 ctx.records[id]=r
 local exp=assert(Slots.expand(r,id))
 if i<=2 then
  assert(r.mods:find("3a402c7e"))
  assert(not table.find(exp.mods.installed,0x3A402C7E))
  assert(#exp.mods.installed*8==#r.mods-8 and Slots.same_record(r,db[Slots.slot_key(id)]))
 else assert(#exp.mods.installed*8==#r.mods) end
 cars[id]={id=id,rec=r,def=Slots.BY_ID[id],handle=i,state="ready",exp=exp}
 claims[r.rid]={id=id,h=i}
 table.insert(order,id)
end
print("PASS L03 recovery and R02 expansion / all five records / unchanged paint and remaining mods")
local c=cars.R02
play.c=c;play.remote=true;play.drop={x=10,y=10,z=1,hd=0}
assert(Slots.begin_take(ctx,c.id,c.rec.rid))
failWrite=true
assert(not G30.roadHandover(c,1,10,10,1))
assert(db[loanKey]==nil and db[Slots.slot_key(c.id)] and #order==5)
failWrite=false
state("delivery")
delivery(2,1,c,.5,0,0)
assert(play.state=="ground" and part==0 and not stolen)
delivery(2,1,c,.5,0,0)
assert(play.state=="out" and not freeze and not db[Slots.slot_key(c.id)] and #order==4 and not ctx.tx)
for i=1,200 do
 run.now=i
 driver=i>=80 and i<=125 or i>=135
 if i==80 then part=0x3A402C7E;stolen=true end
 if i==150 then carx+=3 end
 driveTick(2,300,200,1,false)
 assert(play.state=="out" and db[loanKey].id=="R02" and not freeze and part==0)
end
assert(not play.waiting)
lastAlive=false
driveTick(2,300,200,1,false)
run.now+=4
driveTick(2,300,200,1,false)
assert(run.recovery and db[loanKey].id=="R02")
print("PASS write failure / 79s unattended / 46s seated / exit & re-enter / move / lost handle keeps loan")
'''
test=w/'check/delivery.luau';test.write_text(code,encoding='utf-8')
subprocess.run([Path(sys.argv[1])/'luau.exe',test],check=True)


