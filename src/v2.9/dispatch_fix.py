from pathlib import Path
def patch(src,g,phone):
 def inject(old,new):
  nonlocal g
  assert g.count(old)==1,old
  g=g.replace(old,new)
 def read(n):return (src/n).read_text(encoding='utf-8-sig')
 inject('local function start_load()',read('missing.luau')+'\nlocal function start_load()')
 inject('            if q or existing then','''            c.missingSince=nil
            if q and not existing and G30.missingDisplay(c,q) then
                log30("DISPLAY expired slot="..id.." rid="..c.rec.rid)
                claims[c.rec.rid]=nil
                q=nil
            end
            if q or existing then''')
 inject('local function tick30(dt)',read('watch.luau')+'\nlocal function tick30(dt)')
 inject('    local covered=duringCut(p,inside)','    if G30.watchDisplays(inside) then return end\n    local covered=duringCut(p,inside)')
 inject('        and run.failed+run.blocked==0 and not ctx.tx and ctx.writable and not run.error','''        and run.blocked==0 and not ctx.tx and not ctx.tx_blocked and ctx.writable and not run.error
        and (swap or not loan_outstanding())
    if not ready and (dispatchStatus=="idle" or dispatchStatus=="changed") then
        if run.phase=="loading" or run.phase=="preparing" or run.phase=="idle" then result.status="preparing"
        elseif run.phase=="away" then result.status="busy" end
    end''')
 inject('        pending={id=id,rid=rid,chk=chk}','''        if not controlled(c) or not Slots.same_record(c.rec,Slots.store.get(Slots.slot_key(id))) then
            log30("PHONE unavailable slot="..id.." state="..tostring(c.state))
            return "changed"
        end
        pending={id=id,rid=rid,chk=chk}''')
 inject('            table.insert(result.items,{id=k,rid=r.rid,chk=r.chk,name=tostring(r.name or k),out=outside==true,','''            local unavailable=not outside and (c.state~="ready" or not live30(c.handle))
            table.insert(result.items,{id=k,rid=r.rid,chk=r.chk,name=tostring(r.name or k),out=outside==true,unavailable=unavailable==true,''')
 inject('    if not Club.open() or Club.left()>0 or using(p) or (play.state~="idle" and not swap) or film.name or run.phase~="away" or ctx.tx or not ctx.writable or (not swap and vise.storage.get(loanKey)) then return reject("busy") end','''    if not Club.open() or Club.left()>0 or using(p) or (play.state~="idle" and not swap) or film.name or run.phase~="away" or ctx.tx or ctx.tx_blocked or run.blocked~=0 or run.recovery or not ctx.writable or (not swap and loan_outstanding()) then return reject("busy") end''')
 def ui(old,new):
  nonlocal phone
  assert phone.count(old)==1,old
  phone=phone.replace(old,new)
 ui('    offline = "离线", recovery = "待恢复冲突",','    offline = "离线", recovery = "待恢复冲突", preparing = "正在核对车辆",')
 ui('out = r.out == true, engine =','out = r.out == true, unavailable = r.unavailable == true, engine =')
 ui('    if meta.canCall ~= true then','''    if meta.status=="preparing" then return "正在核对车辆" end
    if it.unavailable then return "该车未就绪" end
    if meta.canCall ~= true then'''.replace('该车未就绪','车辆未就绪'))
 ui('if not it or it.chk ~= c.chk or it.out ~= c.out or newMeta.canCall ~= true then','if not it or it.unavailable or it.chk ~= c.chk or it.out ~= c.out or newMeta.canCall ~= true then')
 ui('local why = (not it or it.chk ~= c.chk or it.out ~= c.out)','local why = (not it or it.unavailable or it.chk ~= c.chk or it.out ~= c.out)')
 ui('    elseif res.canCall ~= true then why = word(res.status)','    elseif it.unavailable then why = "车辆未就绪"\n    elseif res.canCall ~= true then why = word(res.status)')
 from delivery_fix import patch_delivery
 return patch_delivery(src,g),phone
if __name__=='__main__':
 import sys
 src=Path(__file__).parent
 old=Path((src.parent/'bankcheck/call-backup.txt').read_text(encoding='utf-8-sig').strip())
 out=src.parent/'package/scripts'
 for name,body in zip(['gallery30_play','gallery30_phone'],patch(src,(old/'gallery30_play.luau').read_text('utf-8-sig'),(src/'base/gallery30_phone.luau').read_text('utf-8-sig'))):
  (out/(name+'.luau')).write_text(body,encoding='utf-8',newline='\n')

