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
local x,y,z=3250,-1550,28
local parts={}
for _,name in ipairs({"pgv2_floor","pg181_ceilingalt","pg18_west","pg18_east"}) do
 table.insert(parts,{name=name,key=vise.mm3_64(name),x=x,y=y})
end
    for i=-1,50 do
     local name=if i==-1 then "pgv1_hall2" else string.format("pgv1_kit%03d",i)
     table.insert(parts,{name=name,key=vise.mm3_64(name),x=if i==-1 then x else x-8.39,y=if i==-1 then y else y-53.2})
    end
local time,clock,finished=0,0,false
vise.on_tick(function(dt)
 if finished or not vise.native.available() then return end
 local ped=n("PLAYER::PLAYER_PED_ID","->h")
 if not good(ped) then return end
 local a,b,c=pos(ped)
 if math.abs(a-x)>13.5 or math.abs(b-y)>54.5 or math.abs(c-z)>6 then return end
 time+=dt;clock+=dt
 if clock<.075 then return end
 clock=0
 local count,queued=0,0
 for i,u in ipairs(parts) do
  if not good(u.h) then
   if not u.request then
    if not n("STREAMING::IS_MODEL_VALID","u64->b",u.key) then log("invalid %s",u.name);finished=true;return end
    n("STREAMING::REQUEST_MODEL","u64->",u.key);u.request=true
   elseif n("STREAMING::HAS_MODEL_LOADED","u64->b",u.key) then
    local h=locate(u.x,u.y,z,u.key)
    if h then
     n("ENTITY::SET_ENTITY_AS_MISSION_ENTITY","h,b,b->",h,true,true)
     n("ENTITY::FREEZE_ENTITY_POSITION","h,b->",h,true)
     n("ENTITY::SET_ENTITY_COLLISION","h,b,b,b->",h,false,false,false)
     move(h,u.x,u.y,z,0)
     u.h=h
    elseif not u.sent and queued<4 then
     u.sent=n("VISE::_CREATE_OBJECT","u64,v3,b->i32",u.key,u.x,u.y,z,false)==1
     queued+=1
    end
   end
  end
  if good(u.h) then count+=1 end
 end
     if queued>0 or count==#parts or time>20 then log("PARTS %d/%d queue=%d t=%.2f",count,#parts,queued,time) end
 if count==#parts or time>20 then finished=true end
end)
