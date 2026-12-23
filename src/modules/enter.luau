-- Offline isolated runner only. Room support test, no stock vehicle selected.
local function log(fmt,...) vise.log("[LAB30] "..string.format(fmt,...)) end
local function n(name,sig,...)
 local ok,a,b,c=pcall(vise.native.call,name,sig,...)
 if not ok then log("CALL failed %s %s",name,tostring(a));return nil end
 return a,b,c
end
local function good(h) return h and vise.native.handle_valid(h) and n("ENTITY::DOES_ENTITY_EXIST","h->b",h) end
local function pos(h) return n("ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true) end
local function move(h,x,y,z,hd)
 n("ENTITY::SET_ENTITY_COORDS_NO_OFFSET","h,v3,b,b,b,f32->",h,x,y,z,false,false,false,0)
 n("ENTITY::SET_ENTITY_HEADING","h,f32->",h,hd)
 n("ENTITY::SET_ENTITY_VELOCITY","h,v3->",h,0,0,0)
end
local function locate(x,y,z,key)
 for _,m in ipairs({true,false}) do
  local obj=n("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE","v3,f32,u64,u64,b->h",x,y,z,20,key,0,m)
  if good(obj) and n("ENTITY::GET_ENTITY_MODEL","h->u64",obj)==key then return obj end
 end
end
local x,y,z,hd,ox,oy,oz,room,car
local key=vise.mm3_64("pg181_hall")
local model="0xBF0A70C52349C98F" -- vise-validate: model-hash

local phase="start"
local t,dtLog=0,0
local function nextState(name) phase=name;t=0;dtLog=0;log("state=%s",phase) end
local function sample(tag,h)
 local a,b,c=pos(h)
 local s=n("ENTITY::GET_ENTITY_SPEED","h->f32",h)
 log("%s t=%.2f local=%.3f %.3f %.3f speed=%.2f",tag,t,a-x,b-y,c-z,s or -1)
 return a-x,b-y,c-z
end
local function protect(p)
 local a,b,c=pos(p)
 if c<z-1.0 or math.abs(a-x)>14 or math.abs(b-y)>54.5 then
  log("ABORT ped below/outside room Z=%.3f",c-z)
  move(p,ox,oy,oz+0.1,hd)
  nextState("stop")
  return false
 end
 return true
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

vise.ui.on_hud(drawFilm)
vise.exports.provide("g30.intro",function() return {busy=film.name~=nil} end)
vise.on_unload(function() endFilm("unload") end)
vise.on_tick(function(dt)
 updateFilm(dt)
 if phase=="stop" then endFilm("abort") end
 if phase=="present" then
  if film.name then
   local ok,g=pcall(vise.exports.call,"g30.gate")
   if ok and type(g)=="table" and (g.all_ok or (g.phase=="away" and g.failed==0 and g.ready==g.occupied)) then releaseFilm() end
  end
  return
 end
 if phase=="stop" or not vise.native.available() then return end
 local p=n("PLAYER::PLAYER_PED_ID","->h")
 if not good(p) then return end
 t+=math.min(dt or .016,.1)
 dtLog+=dt or .016
 local poll=dtLog>=.25
 if poll then dtLog=0 end
 if phase=="start" then
  if t<2 then return end
  local v=n("PED::GET_VEHICLE_PED_IS_USING","h,b->h",p,false)
  if good(v) then nextState("stop");log("on foot required");return end
  ox,oy,oz=pos(p)
  if math.abs(ox)+math.abs(oy)<2 then return end
  hd=n("ENTITY::GET_ENTITY_HEADING","h->f32",p)
  x,y,z=3250,-1550,28

  log("key=%s origin=%.3f %.3f %.3f",key,x,y,z)
  nextState("request")
 elseif phase=="request" and poll then
  local valid=n("STREAMING::IS_MODEL_VALID","u64->b",key)
  if valid then
   n("STREAMING::REQUEST_MODEL","u64->",key)

   nextState("model")
  elseif t>10 then log("MODEL INVALID");nextState("stop") end
 elseif phase=="model" and poll then
  if n("STREAMING::HAS_MODEL_LOADED","u64->b",key) then
   local lo,hi=buffer.create(16),buffer.create(16)
   n("MISC::GET_MODEL_DIMENSIONS","u64,buf,buf->",key,lo,hi)
   log("model=%.2f %.2f %.2f",buffer.readf32(hi,0)-buffer.readf32(lo,0),buffer.readf32(hi,4)-buffer.readf32(lo,4),buffer.readf32(hi,8)-buffer.readf32(lo,8))
   room=locate(x,y,z,key)
   if not room then log("room queue=%s",tostring(n("VISE::_CREATE_OBJECT","u64,v3,b->i32",key,x,y,z,false))) end
   nextState("locate")
  elseif t>12 then log("model timeout");nextState("stop") end
 elseif phase=="locate" and poll then
  room=locate(x,y,z,key)
  if room then
   n("ENTITY::SET_ENTITY_AS_MISSION_ENTITY","h,b,b->",room,true,true)
   n("ENTITY::FREEZE_ENTITY_POSITION","h,b->",room,true)
   n("ENTITY::SET_ENTITY_COLLISION","h,b,b,b->",room,true,true,false)
   move(room,x,y,z,0)
   sample("ROOM",room)
   beginFilm("REVEAL")
  nextState("ready")
  elseif t>8 then log("room locate failed");nextState("stop") end
 elseif phase=="ready" and t>1 then
  if not coveredNow() then
   if t>2.5 then nextState("stop");endFilm("no_cover") end
   return
  end
  sample("ROOM",room)
  move(p,x,y-49,z+1.5,0)
  nextState("ped")


 elseif phase=="ped" then
  if poll then
   local a,b,c=sample("LAND",p)
   if math.abs(c-1.03)<.05 then holdPed(p); if t>2 then nextState("present") end end
  end
 end
end)
log("V2.1 enter-only: F3/F4 are handled by the flow controller; no protect/teleport after present")

