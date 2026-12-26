-- Discard only a vanished display handle. A live, moved, occupied, or
-- unidentifiable vehicle must never be deleted or adopted by proximity.
function G30.missingDisplay(c,q)
    if not q or q.id~=c.id or not q.h or not c.rec or not ctx or not ctx.writable or ctx.tx or ctx.tx_blocked
        or run.error or run.recovery or run.blocked~=0 or not ctx.records
        or not Slots.same_record(ctx.records[c.id],c.rec) then return false end
    local ok,exists=pcall(N30,"ENTITY::DOES_ENTITY_EXIST","h->b",q.h)
    if not ok or exists~=false then return false end
    if Slots.store.get(loanKey) or Slots.store.get(legacyLoanKey) or Slots.store.get(depositKey) then return false end
    return Slots.same_record(c.rec,Slots.store.get(Slots.slot_key(c.id)))==true
end
