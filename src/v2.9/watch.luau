-- Recheck one display slot per interval after an in-session save load.
-- Re-use prepare_batch for the two occupancy checks and normal fit/verify.
function G30.watchDisplays(inside)
    if inside or run.phase~="away" or run.inside or run.recovery or run.error or run.blocked~=0
        or play.state~="idle" or play.c or dep or film.name or pending or not ctx or not ctx.writable
        or ctx.tx or ctx.tx_blocked or Club.busy or #order==0 or run.now<(run.nextDisplayCheck or 0) then return false end
    run.nextDisplayCheck=run.now+0.20
    run.checkIndex=((run.checkIndex or 0)%#order)+1
    local c=cars[order[run.checkIndex]]
    if not c or not c.rec or c.state~="ready" then return false end
    local q=claims[c.rec.rid]
    if not q or q.h~=c.handle or q.id~=c.id then return false end
    if live30(c.handle) then c.missingSince=nil;return false end
    if not c.missingSince then c.missingSince=run.now;return false end
    if run.now-c.missingSince<0.65 or not G30.missingDisplay(c,q) then return false end
    log30("DISPLAY stale slot="..c.id.." rechecking garage")
    start_load()
    return true
end
