-- Purchase templates can contain a factory anti-theft mod. Keep the signed
-- original intact on disk. Filter only ELITE records at expansion / capture.
function Slots.isElite(rec)
    return type(rec)=="table" and type(rec.rid)=="string" and rec.rid:match("^em%d+%-%x+%-%x+$")~=nil
end
function Slots.deliveryMods(rec)
    if not Slots.isElite(rec) then return rec.mods end
    local clean=rec.mods:gsub("%x%x%x%x%x%x%x%x",function(hex)
        local n=tonumber(hex,16)
        if n==0x8BC8BE8D or n==0x3A402C7E or n==0xBCD8A25F or n==0x2147F71C or n==0x6CFDDD3E then return "" end
        return hex
    end)
    return clean
end
