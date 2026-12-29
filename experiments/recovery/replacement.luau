-- Deliberately reclaim the same public name, with no old ticket or native access.
local rpc=vise.exports
local beat=0
rpc.provide(channel.."pulse",function() return 0,beat end)
vise.on_tick(function()
    beat+=1
    if beat==1 then
        local ok,accepted=pcall(rpc.call,channel.."start",mode)
        vise.log("[KukuReplacement] attempted replay accepted="..tostring(ok and accepted==true))
    end
end)
