from pathlib import Path
import hashlib,sys,zipfile
from dispatch_fix import patch
src=Path(__file__).resolve().parent
w=src.parent
def sha(b):return hashlib.sha256(b).hexdigest().upper()
def load(n,h):
 b=(src/n).read_bytes()
 assert sha(b)==h,n
 return b.decode('utf-8-sig').replace('\r\n','\n')
def write(f,s):f.write_bytes(s.encode('utf-8'))
orig=load('play27.luau','3B84BC1C4ACA1E89E0EADE32A5080D61F1F6E8FB1636A6A4885B4FE53AAFB572')
phone=load('phone28.luau','51714A65F71E25F1D40A701B83619136DFD4CEFF4ADEA40E2B4DA40AC8A5A4BC')
em=load('em034.luau','61C726AA72A244DE1F598CCADB58845BCC0F79BBD036A5161271052359D412F5')
standalone,ph=patch(src,orig,phone)
def update(g):
 def replace(a,b):
  nonlocal g
  assert g.count(a)==1,a
  g=g.replace(a,b)
 # Only parked Gallery records are expanded. Never rewrite the saved checksum in place.
 start=g.index('function Slots.isElite(rec)')
 end=g.index('function Slots.deliveryMods(rec)',start)
 g=g[:start]+'''function Slots.isGallery(rec)
    return type(rec)=="table" and rec.st=="parked" and type(rec.rid)=="string" and #rec.rid>0
end
'''+g[end:]
 g=g.replace('Slots.isElite(','Slots.isGallery(').replace('Filter only ELITE records','Filter only Gallery records')
 g=g.replace('G30.preparePurchase','G30.prepareGalleryCar').replace('ELITE ownership ','GALLERY ownership ')
 # Fallible preparation runs while the car is still safe in the bay.
 replace('function G30.roadHandover(c,h,x,y,z)','function G30.roadHandover(c,h,x,y,z,driver)')
 replace('not Slots.same_record(c.rec,original) or loan_outstanding() or not solo(h,nil)','not Slots.same_record(c.rec,original) or loan_outstanding() or not solo(h,driver)')
 replace('    play.waiting={x=x,y=y}', '    if driver then hide_all() end\n    play.waiting={x=x,y=y}')
 replace('    log30("DELIVERED "..c.id.." parked outside")','    log30("DELIVERED "..c.id..(driver and " exit" or " phone"))')
 start=g.index('    pcall(cleanup_out_strays,c)',g.index('local function departure('))
 end=g.index('\nend\nlocal ux =',start)
 g=g[:start]+'''    local ok,why=G30.roadHandover(c,h,x,y,z,p)
    if not ok then
        log30("EXIT abort "..c.id.." reason="..tostring(why))
        state("undo")
    end'''+g[end:]
 start=g.index('    elseif s=="move" then')
 end=g.index('    elseif s=="undo" then',start)
 g=g[:start]+g[end:]
 for var in ['play.state','s']:
  for tag in ['move','pickup']:g=g.replace(' or '+var+'=="'+tag+'"','')
 g=g.replace('play.state=="pickup" or play.state=="out"','play.state=="out"')
 replace('    if not live30(h) then return 0 end\n    local ok,cur=', '    if not live30(h) then return 0 end\n    local ok,cur=')
 replace('local function register_gate()\n','local function register_gate()\n    log30("Gallery30 v2.9 ready / delivery=handover")\n')
 assert 'CLAIM MISS' not in g and 'retain30' not in g and 'STALE CLAIM' not in g
 assert 't>25 or vise.input' not in g and 'state("pickup")' not in g
 assert len(g.encode())<262144
 return g
for f,g in [('package/scripts/gallery30_play.luau',update(standalone)),('combined/gallery30_play.luau',update(em)),('package/scripts/gallery30_phone.luau',ph)]:
 write(w/f,g)
 print(f,len(g.encode()),sha(g.encode()))
