from pathlib import Path
import sys,subprocess
w=Path(__file__).resolve().parents[1]
def tests(g,label):
 base=(w/'check/delivery.luau').read_text(encoding='utf-8')
 base=base.replace('local function controlled()', '''local V242={GATE_DROP={x=10,y=10,z=1}}
local function releaseFilm()end
local function speed30(h)return 0 end
local hidden=false
local function hide_all()hidden=true end
local function controlled()''').replace('return k=="VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY"','return k=="VEHICLE::GET_IS_VEHICLE_ENGINE_RUNNING" or k=="VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY"')
 base=base.replace('local function driveTick(',g[g.index('local function departure('):g.index('local ux = { carId=')]+'local function driveTick(')
 base=base[:base.index('state("delivery")\ndelivery(2,1,c,.5')] + '''
play.remote=nil;driver=true
assert(G30.prepareGalleryCar(c,1) and not stolen and part==0)
state("prepare")
play.grounded=true
run.now=1;driveTick(2,10,10,1,false); assert(play.state=="prepare")
run.now=2;driveTick(2,10,10,1,false); assert(play.state=="out" and hidden and not freeze)
for t=3,150 do
 run.now=t;driver=(t<45 or t>80)
 driveTick(2,10,10,1,false)
 assert(play.state=="out" and db[loanKey].id=="R02" and #order==4)
end
local standard=Slots.copy(cars.L01.rec)
local old=standard.mods
standard.mods=old.."3a402c7e";standard.chk=Slots.record_chk(standard)
assert(Slots.deliveryMods(standard)==old)
assert(standard.mods==old.."3a402c7e")
local normal=Slots.expand(standard,standard.id or "L01")
assert(normal and #normal.mods.installed*8==#old)
print("PASS manual exit + 148s / driver waits & exits / regular Gallery tracker clean")
'''
 path=w/'check'/('manual-'+label+'.luau')
 path.write_text(base,encoding='utf-8')
 subprocess.run([Path(sys.argv[1])/'luau.exe',path],check=True)
for label,f in [('solo','package/scripts/gallery30_play.luau'),('em','combined/gallery30_play.luau')]:
 g=(w/f).read_text('utf-8')
 tests(g,label)
 for n in ['check-dispatch.py','check-delivery.py']:
  s=(w/'src'/n).read_text('utf-8-sig').replace('package/scripts/gallery30_play.luau',f)
  exec(compile(s,n,'exec'),dict(__file__=str(w/'src'/n)))
