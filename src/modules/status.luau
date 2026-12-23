local elapsed=0
vise.on_tick(function(dt)
 elapsed+=dt
 if elapsed<2 or not vise.native.available() then return end
 elapsed=0
 local call=vise.native.call
 local h=call("PLAYER::PLAYER_PED_ID","->h")
 if not vise.native.handle_valid(h) then return end
 local _,fade=pcall(call,"CAMERA::IS_SCREEN_FADED_IN","->b")
 local _,active=pcall(call,"PLAYER::IS_PLAYER_CONTROL_ON","i32->b",0)
 local _,loading=pcall(call,"DLC::GET_IS_LOADING_SCREEN_ACTIVE","->b")
 local _,air=pcall(call,"ENTITY::IS_ENTITY_IN_AIR","h->b",h)
 vise.log(string.format("[ST30] fade=%s active=%s loading=%s air=%s",tostring(fade),tostring(active),tostring(loading),tostring(air)))
end)
