def patch_delivery(src,g):
 def inject(a,b):
  nonlocal g
  assert g.count(a)==1,a
  g=g.replace(a,b)
 def read(n):return (src/n).read_text(encoding='utf-8-sig')
 def before(token,add): inject(token,add+'\n'+token)
 before("function Slots.record_from_capture(snap, opts)",read("purchase-mods.luau"))
 before('    if rest ~= nil then rec.fit = { rest = rest, src = fit_src or "park" } end','    rec.mods=Slots.deliveryMods(rec)')
 inject("    local mods_s = rec.mods\n    local installed", "    local mods_s = Slots.deliveryMods(rec)\n    local installed")
 if "V242.fit_low_for(r)" in g: before("                local low,mz=V242.fit_low_for(r)","                r.mods=Slots.deliveryMods(r)")
 # Remove late-bound tracker and set ownership on actual, verified purchase entities.
 before('local function beginDrive(c,p)', '''function G30.preparePurchase(c,h)
    if not Slots.isElite(c.rec) then return true end
    local q=claims[c.rec.rid]
    if not q or q.id~=c.id or q.h~=h or not live30(h) or not same_model(model30(h),c.rec.model) then return false end
    if strip_vehicle_tracker(h)~=1 then return false end
    local ok,part=pcall(N30,"VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE","h,u32->u32",h,TRACKER_SLOT_HASH)
    local clear=ok and (part==0 or part==0xFFFFFFFF)
    log30("ELITE ownership "..c.id.." trackerClear="..tostring(clear).." slot="..tostring(part))
    return clear
end''')
 before('        state("place")','''        if not G30.preparePurchase(c,h) then
            endFilm("cancel")
            assert(Slots.abort_take(ctx))
            resetPlay()
            notice("车辆追踪器尚未移除，请重试")
            return true
        end''')
 inject('    play.c=nil\n    play.drop=nil','    play.waiting=nil\n    play.c=nil\n    play.drop=nil')
 before("local function delivery(p,h,c,t,px,py)",read("road-handover.luau"))
 before('        place30(h,{x=d.x,y=d.y,hd=d.hd},d.z+.35)','''        if not G30.preparePurchase(c,h) then
            if t<3 then return end
            assert(Slots.abort_take(ctx))
            resetPlay()
            dispatchStatus="blocked"
            gameTip("车辆追踪器尚未移除，请重试",3)
            return
        end''')
 start=g.index('            dispatchStatus="arrived"')
 end=g.index('local samples={}',start)
 g=g[:start]+'''            local ok,reason=G30.roadHandover(c,h,ax,ay,az)
            if not ok then
                log30("DELIVERY abort "..c.id.." reason="..tostring(reason))
                state("undo")
                return
            end
            gameTip(string.format("车辆已送达 · %s · %.0f 米",c.id,math.sqrt(dist2(px,py,d.x,d.y))),3)
        end
    end
end
'''+g[end:]
 inject('if s=="delivery" or s=="ground" or s=="pickup" then','if s=="delivery" or s=="ground" then')
 inject('    elseif s=="out" then\n        local st=', '''    elseif s=="out" then
        if play.waiting then
            if dist2(x,y,play.waiting.x,play.waiting.y)>=1.5^2 then
                play.waiting=nil
            elseif not v and vise.input.just_pressed("U") and Club.returnOld(p) then
                dispatchStatus="cancelled"
                gameTip("车辆已撤回展馆",2.5)
                return true
            end
        end
        local st=''')
 before('        clear_loan_keys()\n        log30("SOLD/LOST "', '''        if Slots.isElite(c.rec) then
            -- A streaming miss is not proof of sale. Preserve the paid receipt
            -- and loan so the normal startup recovery can verify the slot.
            play.missingAt=play.missingAt or run.now
            if run.now-play.missingAt>3 then
                recovery_fail("delivery_entity_missing",c.id,{slot=c.id,rid=c.rec.rid})
                gameTip("车辆暂时无法定位，已保留记录，请重启恢复",4)
            end
            return true
        end''')
 before('    local q=claims[c.rec.rid]\n    if not q or q.h~=h or q.id~=c.id or not live30(h) or not same_model(model30(h),c.rec.model) then\n        error("lost vehicle; restart to recover")','    play.missingAt=nil')
 before('        if play.outStolen==nil then','''        if Slots.isElite(c.rec) and (play.waiting or v==h) then
            if ((v==h and not play.ownerChecked) or st) and run.now>=(play.nextOwnerCheck or 0) then
                local verified=G30.preparePurchase(c,h)
                if v==h then play.ownerChecked=verified end
                play.nextOwnerCheck=run.now+2
            end
            -- A delivered car awaiting pickup or being driven isn't a sale.
            st=false
        end''')
 before('    play.waiting=nil\n    play.c=nil','    play.ownerChecked=nil;play.nextOwnerCheck=nil;play.missingAt=nil')
 return g



