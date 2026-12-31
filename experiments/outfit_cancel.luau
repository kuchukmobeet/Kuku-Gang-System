-- Resource-only check for the model/outfit pair observed by KukuLook2.
-- No entity lookup, creation, dressing or changes to the player.
local model,outfit="0xBF7AE364541B5534",0xBFBDBC96
local api=vise.native
local tick,issued,released,epoch=0,0,0,0
local job,old,done=nil,nil,false
local function log(s) vise.log("[KukuRetry1] "..s) end
local function release()
    if not job then return true end
    local current=job
    job=nil
    local ok=pcall(api.call,"MISC::_RELEASE_OUTFIT_REQUEST","h->",current.handle)
    if ok then released+=1 end
    return ok
end
local function finish(reason)
    if done then return end
    done=true
    if not release() then reason="release-error" end
    log(reason.." tick="..tick.." issued="..issued.." releaseCalls="..released)
end
local function poll(token)
    if token~=job or token.epoch~=epoch then return "stale" end
    local ready=api.call("MISC::_HAS_OUTFIT_REQUEST_LOADED","h->b",token.handle)
    if type(ready)~="boolean" then return "unknown" end
    return if ready then "ready" else "pending"
end
local function step()
    tick+=1
    if tick>180 then return finish("timeout") end
    if not job then
        if api.call("STREAMING::IS_MODEL_VALID","u64->b",model)~=true then return finish("invalid-model") end
        local h=api.call("VISE::_REQUEST_MODEL_OUTFIT","u64,u32->h",model,outfit)
        if type(h)~="string" or #h~=16 or h==string.rep("\0",16) then return finish("refused") end
        issued+=1
        epoch+=1
        job={handle=h,epoch=epoch}
        if old then
            log("retry sameHandle="..tostring(h==old.handle).." oldPoll="..poll(old))
            return
        end
        local state=poll(job)
        log("first="..state)
        if state~="pending" then return finish("no-pending-window") end
        old=job
        if not release() then return finish("cancel-release-error") end
        return
    end
    local state=poll(job)
    if state~="pending" then finish("retry="..state) end
end
vise.on_tick(function()
    if done or not api.available() then return end
    local ok,err=pcall(step)
    if not ok then finish("error "..tostring(err)) end
end)
vise.on_unload(function(reason) if reason~="shutdown" then finish("unload") end end)
log("registered")
