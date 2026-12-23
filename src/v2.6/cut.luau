-- A bounded ring of game UI textures. No helper process, log polling or HUD plugin.
local D=require("ui_kit_draw")
local C={}
function C.clear(f)
    for _,v in pairs(f.pics or {}) do pcall(vise.gameui.picture_release,v.key) end
    f.pics=nil
end
local function image(f,i)
    f.pics=f.pics or {}
    local slot=i%5
    local old=f.pics[slot]
    if old then
        if old.index==i then return old end
        pcall(vise.gameui.picture_release,old.key)
        f.pics[slot]=nil
    end
    local path=string.format("g30_shutter221/%s-%03d.jpg",f.name,i)
    local name="g260_"..f.name.."_"..i
    local ok,key=pcall(vise.gameui.picture_load,path,name)
    if ok and type(key)=="string" then
        local pic={index=i,key=key,name=name}
        f.pics[slot]=pic
        return pic
    end
    if not f.warn then vise.log("[G260] frame unavailable; using animated shutter"); f.warn=true end
    return nil
end
local function curtain(f,w,h,a)
    local q=math.clamp(f.t/1.7,0,1)
    local y=(1-(1-q)^3)*h
    D.rect(0,0,w,y,{21,23,28,a})
    for j=0,17 do D.rect(0,y-j*h/18-2,w,2,{45,47,54,a}) end
    D.rect(0,y-4,w,4,{209,180,122,a})
    local logo=D.picture("g30_shutter221/gallery.png","g260_wait")
    if logo then D.image(logo,w/2-72,h/2-72,144,144,{255,255,255,a*q}) end
end
local function draw(f)
    local w,h=D.width(),D.height()
    local a=f.fade and math.clamp(1-(f.t-f.fade)/.36,0,1) or 1
    D.rect(0,0,w,h,{0,0,0,a})
    if D.count()==0 then return end
    f.frames=(f.frames or 0)+1
    if f.t<8 then
        local i=math.min(192,math.floor(f.t*24)+1)
        if f.last~=i then
            f.last=i
            f.pic=image(f,i)
            if f.pic then f.count+=1 else f.miss+=1 end
        end
        local opacity=math.min(1,(8-f.t)*3)*a
        if f.pic then
            local s=math.min(w/1280,h/720)
            D.image(f.pic,(w-1280*s)/2,(h-720*s)/2,1280*s,720*s,{255,255,255,opacity})
        else curtain(f,w,h,opacity) end
    elseif not f.fade then
        local q=(f.t%1.4)/1.4
        D.rect(w/2-72,h*.88,144,2,{48,48,48,1})
        D.rect(w/2-72+108*(.5-.5*math.cos(q*6.28318)),h*.88,36,2,{224,211,175,1})
    end
end
function C.frame(f,dt)
    D.begin_frame(dt)
    local ok,err=true,nil
    if D.backend()=="game" then ok,err=pcall(draw,f) else f.failed=true end
    D.end_frame()
    if D.backend()~="game" then f.failed=true end
    if not ok and not f.failed then f.failed=true;vise.log("[G260] cut: "..tostring(err)) end
end
return C
