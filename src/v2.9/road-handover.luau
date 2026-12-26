-- The road delivery itself is the handover. No pickup timer or seat polling.
function G30.roadHandover(c,h,x,y,z)
    local original=Slots.store.get(Slots.slot_key(c.id))
    if not Slots.same_record(c.rec,original) or loan_outstanding() or not solo(h,nil)
        or not table.find(order,c.id) or cars[c.id]~=c then return false,"record_or_seat" end
    local loan={v=1,id=c.id,rid=c.rec.rid,rec=c.rec,t=Slots.now(),last={x=x,y=y,z=z}}
    if not Slots.store.set(loanKey,loan) then return false,"write" end
    local item=Slots.store.get(loanKey)
    if type(item)~="table" or item.v~=1 or item.id~=c.id or item.rid~=c.rec.rid
        or not Slots.same_record(c.rec,item.rec) then return false,"readback" end
    if not Slots.commit_take(ctx,c.id,c.rec.rid) then return false,"commit" end
    table.remove(order,assert(table.find(order,c.id)))
    cars[c.id]=nil
    run.occupied=#order
    run.ready=math.max(0,run.ready-1)
    run.inside=false
    run.phase="away"
    play.waiting={x=x,y=y}
    state("out")
    -- No sweep around a remote delivery. Nearby cars may belong to the player.
    play.outLateSweep=true
    N30("ENTITY::SET_ENTITY_VELOCITY","h,v3->",h,0,0,0)
    N30("ENTITY::FREEZE_ENTITY_POSITION","h,b->",h,false)
    log30("DELIVERED "..c.id.." parked outside")
    return true
end
