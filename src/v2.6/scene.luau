-- Gallery 30 | VODKA shared mode. Only create our own streamed props.
local S={}
local N=vise.native.call
local origin={3250,-1550,28}
local items={}
local function add(name,kit)
    table.insert(items,{name=name,key=vise.mm3_64(name),x=origin[1]-(kit and 8.39 or 0),y=origin[2]-(kit and 53.2 or 0),z=origin[3]})
end
add("pg181_hall")
for _,name in ipairs({"pgv2_floor","pg181_ceilingalt","pg18_west","pg18_east","pgv1_hall2"}) do add(name) end
for i=0,50 do add(string.format("pgv1_kit%03d",i),true) end
local function exists(h)
    return h and vise.native.handle_valid(h) and N("ENTITY::DOES_ENTITY_EXIST","h->b",h)
end
local function match(u,h)
    return exists(h) and N("ENTITY::GET_ENTITY_MODEL","h->u64",h)==u.key
end
local function find(u)
    for _,mission in ipairs({true,false}) do
        local h=N("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE","v3,f32,u64,u64,b->h",u.x,u.y,u.z,20,u.key,0,mission)
        if match(u,h) then return h end
    end
end
local function mount(u,h)
    local solid=u==items[1]
    N("ENTITY::SET_ENTITY_AS_MISSION_ENTITY","h,b,b->",h,true,true)
    N("ENTITY::FREEZE_ENTITY_POSITION","h,b->",h,true)
    N("ENTITY::SET_ENTITY_COLLISION","h,b,b,b->",h,solid,solid,false)
    N("ENTITY::SET_ENTITY_COORDS_NO_OFFSET","h,v3,b,b,b,f32->",h,u.x,u.y,u.z,false,false,false,0)
    N("ENTITY::SET_ENTITY_HEADING","h,f32->",h,0)
    N("ENTITY::SET_ENTITY_VELOCITY","h,v3->",h,0,0,0)
    u.h=h
end
local stable,clock,now,scan=0,0,0,1
local online,reported=false,false
local function step(u)
    if u.h and match(u,u.h) then return true end
    if u.h then u.h=nil;u.sent=nil;u.request=nil end
    if not u.request then
        if not N("STREAMING::IS_MODEL_VALID","u64->b",u.key) then return false end
        N("STREAMING::REQUEST_MODEL","u64->",u.key)
        u.request=true
        return false
    end
    if not N("STREAMING::HAS_MODEL_LOADED","u64->b",u.key) then return false end
    local h=find(u)
    if h then mount(u,h); return true end
    if not u.sent and N("VISE::_CREATE_OBJECT","u64,v3,b->i32",u.key,u.x,u.y,u.z,false)==1 then u.sent=true end
    return false
end
function S.ready(dt,p,x,y,z)
    dt=math.clamp(dt or .016,0,.1)
    clock+=dt
    if stable<4 then
        if math.abs(x)+math.abs(y)<2 or N("DLC::GET_IS_LOADING_SCREEN_ACTIVE","->b") or not N("CAMERA::IS_SCREEN_FADED_IN","->b") then
            stable=0;return false
        end
        local inHall=math.abs(x-3250)<14 and math.abs(y+1550)<55 and math.abs(z-28)<7
        stable=inHall and 4 or stable+dt
        if stable<4 then return false end
        vise.log("[G260] PLAYER ready; mounting room in place")
    end
    -- Keep the floor checked during gameplay; no recurring searches for other mods' objects.
    if online then
        if clock<.5 then return true end
        clock=0
        if match(items[1],items[1].h) and match(items[scan],items[scan].h) then
            scan=scan%#items+1
            return true
        end
        online=false;scan=1;now=0
    end
    now+=dt
    if clock<.055 then return false end
    clock=0
    if not step(items[1]) then scan=1
    else
        if scan<2 then scan=2 end
        -- Work in small groups. Do not move the player to force streaming.
        local firstMissing=nil
        for i=scan,math.min(scan+3,#items) do
            if not step(items[i]) and not firstMissing then firstMissing=i end
        end
        scan=firstMissing or scan+4
        if scan>#items then
            online=true;scan=1;reported=false
            vise.log("[G260] scene ready 57/57")
            return true
        end
    end
    if now>24 and not reported then
        reported=true
        vise.log("[G260] waiting for model "..items[scan].name)
        pcall(vise.gameui.notice,"tip","GALLERY 30","展馆资源未就绪，请检查 VISE 与 mods/stream/Gallery30",nil,5)
    end
    return false
end
return S
