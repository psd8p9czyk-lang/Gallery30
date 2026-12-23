local x,y,z=3250,-1550,28
local ev=vise.joaat("postfx_exposure")
local active=false
local clockState
local function set(v)
 if active==v then return end
 active=v;vise.log("[LIGHTV1] "..tostring(v))
 if v then
  vise.native.call("VISE::_SET_TIMECYCLE_VAR_OVERRIDE","u32,f32->b",ev,2.12)
  -- V1.5: lock the showroom to midnight (no sunlight) so only our cool-white lights colour the room; no yellow daylight cast.
  local function read(name) return vise.native.call("CLOCK::GET_CLOCK_"..name,"->i32") end
  clockState={read("HOURS"),read("MINUTES"),read("SECONDS"),vise.native.call("CLOCK::_IS_CLOCK_PAUSED","->b")}
  vise.log("[CLOCK181] saved "..clockState[1].." "..clockState[2].." "..clockState[3])
  vise.native.call("CLOCK::SET_CLOCK_TIME","i32,i32,i32,b->",0,0,0,true)
  vise.native.call("CLOCK::PAUSE_CLOCK","b->",true)
 else
  vise.native.call("VISE::_CLEAR_TIMECYCLE_VAR_OVERRIDE","u32->b",ev)
  if clockState then
   vise.native.call("CLOCK::SET_CLOCK_TIME","i32,i32,i32,b->",clockState[1],clockState[2],clockState[3],true)
   vise.native.call("CLOCK::PAUSE_CLOCK","b->",clockState[4])
   vise.log("[CLOCK181] restored")
   clockState=nil
  end
 end
end
-- World lighting drives automatic exposure of the in-world handset.
-- Interpolate in stops, preserving the relative shape and colour of every light.
local power=12
local phoneBlend=0
local phoneOpen=false
local function phoneLighting(dt)
 local ok,open=pcall(function() return vise.gameui.phone.is_open() end)
 local want=ok and open==true
 if want~=phoneOpen then
  phoneOpen=want
  vise.log("[G230] phone lighting "..(want and "reading" or "restore"))
 end
 local before=phoneBlend
 local step=math.clamp(dt or .016,0,.05)
 phoneBlend=math.clamp(before+(want and step/.32 or -step/.82),0,1)
 local u=phoneBlend*phoneBlend*(3-2*phoneBlend)
 power=12*(.035/12)^u
 if before~=phoneBlend and (phoneBlend==0 or phoneBlend==1) then
  vise.log(string.format("[G230] light multiplier %.3f",power))
 end
end
local function light(a,b,h,r,p)
 vise.native.call("GRAPHICS::DRAW_LIGHT_WITH_RANGE","v3,i32,i32,i32,f32,f32->",x+a,y+b,z+h,145,205,255,r,p*power)
end
local N=vise.native.call
local bays={}
for row=-7,7 do
 for side=-1,1,2 do table.insert(bays,{x=side*7.4,y=row*6.5}) end
end
local function findCar(d)
 local h=N("VEHICLE::GET_CLOSEST_VEHICLE","v3,f32,u64,i32->h",3250+d.x,-1550+d.y,28.8,2.1,0,70)
 if not h or not vise.native.handle_valid(h) then d.h=nil;return end
 local model=N("ENTITY::GET_ENTITY_MODEL","h->u64",h)
 local lo,hi=buffer.create(16),buffer.create(16)
 N("MISC::GET_MODEL_DIMENSIONS","u64,buf,buf->",model,lo,hi)
 d.h=h
 d.rx=math.clamp((buffer.readf32(hi,4)-buffer.readf32(lo,4))*.5,1.75,3.4)
 d.ry=math.clamp((buffer.readf32(hi,0)-buffer.readf32(lo,0))*.5,.8,1.35)
end
local frame=0
local function fillFloor(stage)
 frame+=1
 local checked=0
 for i,d in ipairs(bays) do
  if frame==1 or i==(frame%30)+1 then findCar(d) end
  d.visible=false
  if d.h and vise.native.handle_valid(d.h) and N("ENTITY::IS_ENTITY_VISIBLE","h->b",d.h) then
   local x,y,z=N("ENTITY::GET_ENTITY_COORDS","h,b->v3",d.h,true)
   if math.abs(x-3250-d.x)<1 and math.abs(y+1550-d.y)<1 then
    d.cx,d.cy=x-3250,y+1550
    d.visible=true
    checked+=1
   end
  end
 end
 if frame==60 then vise.log("[G216] floor masks live="..checked) end
 -- Per-bay illumination of the ground surrounding the live vehicle footprint.
 for i,d in ipairs(bays) do
  if stage>=2+math.floor((i-1)/6) then
   local scale=1
   if d.visible then scale=math.clamp(1.05-.21*d.rx-.19*d.ry,.15,.72) end
   light(d.x,d.y+(d.visible and 3.1 or 0),2.18,4.2,550+300*scale)
  end
 end
 if stage>=7 then
  -- Static world-space fill. End walls have their own indirect light.
  for j=-25,25 do
   light(0,j*2,2.21,3.56,380)
  end
 end
end

local elapsed,stage=0,0
local cues={.5,1.3,2.1,2.9,3.7,4.5,5.3,6.1}
local align=false
local revealDelay=0
local function wash(sign)
 -- One wide soft fill per half of the end wall; keep large lights early in the submission order.
 for side=-1,1,2 do
  light(side*6.25,sign*47.5,3.15,15.8,440)
 end
end
vise.on_tick(function(dt)
 if not vise.native.available() then return end
 local p=vise.native.call("PLAYER::PLAYER_PED_ID","->h")
 if not vise.native.handle_valid(p) then set(false);return end
 local a,b,c=vise.native.call("ENTITY::GET_ENTITY_COORDS","h,b->v3",p,true)
 b-=y
 local inside=math.abs(a-x)<13.5 and math.abs(b)<54.5 and c>z-.5 and c<z+6.1
 local ready=false
 if inside then
  local ok,g=pcall(vise.exports.call,"g30.gate")
  if ok and type(g)=="table" and g.cut then
   align=true
   revealDelay=g.fullFade and 0 or .65
  end
  ready=ok and type(g)=="table" and g.all_ok==true and not g.cut
  if ready then
   local valid,intro=pcall(vise.exports.call,"g30.intro")
   if valid and type(intro)=="table" and intro.busy then ready=false;align=true;revealDelay=0 end
  end
 end
 if not inside then align=false;revealDelay=0 end
 if ready and not active and align then
  align=false
  local ok=pcall(N,"CAMERA::_CUT_GAMEPLAY_CAM_TO_RELATIVE_HEADING_AND_PITCH","f32,f32->",0,-.055)
  if not ok then pcall(N,"CAMERA::_RESET_GAMEPLAY_CAM_HEADING_AND_PITCH","->") end
  elapsed=-revealDelay
  vise.log("[G221] aisle align="..tostring(ok).." wait="..tostring(.5+revealDelay))
 end
 set(ready)
 if not active then elapsed=0;stage=0;phoneBlend=0;phoneOpen=false;power=12;return end
 phoneLighting(dt)
 if vise.input.just_pressed("F8") then elapsed=0;stage=0 end
 elapsed+=math.min(dt,.1)
 while stage<#cues and elapsed>=cues[stage+1] do
  stage+=1
  if stage==8 then vise.log("[G216] 30 panel groups + 9 x 3.73m diffusers active; no ceiling spill from pendants") end
  local ok,played=pcall(function()
   return vise.audio.play("g30_relay19/"..stage..".wav")
  end)
  vise.log(string.format("[CUE19] stage=%d t=%.3f audio=%s",stage,elapsed,tostring(ok and played==true)))
 end
 if stage==0 then return end
 local cx,cy=vise.native.call("CAMERA::GET_FINAL_RENDERED_CAM_COORD","->v3")
 cx,cy=cx-x,cy-y
 wash(-1)
 wash(1)
 if stage==8 then
  -- Centered on the lettering, leave the shutter columns dark.
  for j=-3,3 do light(j*.48,53.78,2.42,1.02,5.8) end
 end
 -- Main light distribution follows the actual straight recesses.
 for j=-7,7 do
  if stage<2+math.floor((j+7)/3) then break end
  local Y=j*6.5
  for sign=-1,1,2 do
   local X=sign*7.4
   -- All bays illuminate from the underside of the recessed ceiling, regardless of camera.
   
   -- Preserve the two paint highlights. Short-range bounce blends the spaces
   -- between consecutive panels without reaching the floor or the aisle.
   if math.abs(cy-Y)>32 then
    light(X,Y,4.30,8.3,2040)
   else
   for m=-1,1,2 do
    local stripX=X+1.68*m
    light(stripX,Y,4.30,7.75,1050)
    if j>-7 and math.abs(cy-Y+3.25)<27 then light(stripX,Y-3.25,4.22,3.36,375*math.clamp((27-math.abs(cy-Y+3.25))/10,0,1)) end
   end
   end
  end
 end
 if stage>=2 then for sign=-1,1,2 do light(sign*7.4,-48.7,2.18,4.2,620) end end
 for j=-4,4 do
  if stage<7 then break end
  -- Measured underside: x +/-0.125, y +/-1.865, z 4.994. Ceiling starts at 5.800.
  -- The renderer exposes radial lights. Keep every influence volume below the slab.
  local Y=j*12
  if math.abs(cy-Y)>32 then
   for m=-1,1,2 do light(0,Y+.9*m,4.13,1.65,245) end
  else
  for k=1,5 do
   local offset=(k-3)*.735
   light(0,Y+offset,4.994-.40,1.12,110)
  end
  end
  
 end
 for j=-8,8 do
  for s=-1,1,2 do light(s*12.47,j*6.5,.14,3.2,150) end
 end
 -- Soft illumination of the work area. No door perimeter emitters.
 light(-8.3,-51.1,2.1,5.8,395)
 light(8.4,-51.1,3.1,6.4,145)
 fillFloor(stage)
 -- Repeat the R11 pair on each 23mm trim, leaving the red insert clear.
 for row=-7,7 do
  if stage<2+math.floor((row+7)/3) then break end
  local Y=row*6.5
  for side=-1,1,2 do
   if math.abs(cy-Y)>25 then
    light(side*3.81,Y,.96,2.66,58)
   else
   for half=-1,1,2 do
    light(side*3.81,Y+half*.64,.96,2.58,30)
    for k=0,7 do
     local v=Y+half*(.50+k*.368)
     local range=math.sqrt((cx-side*3.28)^2+(cy-v)^2)
     if range<8 then
      local t=math.clamp((8-range)/3,0,1)
      light(side*3.28,v,.40,.755,2.05*t*t*(3-2*t))
     end
    end
   end
   end
  end
 end
end)
vise.on_unload(function() set(false) end)

