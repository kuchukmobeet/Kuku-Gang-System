local Wardrobe=require("@/wardrobe")
return function(test,equal,fixture,bound,populated)
local function setup()
    local q,t,h=fixture()
    local tracker=q.field.tracker
    local owner=tracker.ledger.bindings[t.memberId]
    local obj={model="bag",kind="object",exists=true,owned=true,epoch=tracker.epoch,
        frame=1,handle=string.rep("X",16),identity="prop:01:02",parent=false}
    local reply={status="pending",request=7}
    h.releases,h.attaches,h.detaches,h.deletes,h.reads=0,0,0,0,0
    function h.submitProp(ticket,token,model)
        assert(ticket==t and model=="bag")
        reply.token=token
        return 7
    end
    function h.propResult(ticket,id,token)
        assert(ticket==t and id==7)
        h.reads+=1
        return reply
    end
    function h.releasePropRequest(ticket,ped,id,token)
        assert(ticket==t and ped==owner.handle and id==7 and token==reply.token)
        h.releases+=1
        return not h.lost
    end
    function h.propEvidence(ticket,id,handle)
        assert(ticket==t and id=="prop:01:02" and handle==obj.handle)
        return obj
    end
    local function target(ticket,ped,id,handle,model)
        assert(ticket==t and ped==owner.handle and id==obj.identity and handle==obj.handle and model=="bag")
    end
    function h.attach(...) target(...) h.attaches+=1 return true end
    function h.detach(...) target(...) h.detaches+=1 return true end
    function h.retireProp(...)
        target(...)
        assert(obj.parent==false)
        h.deletes+=1
        return true
    end
    function h.propState() return "missing" end
    function h.propAbsence(_,id,handle)
        assert(id==obj.identity and handle==obj.handle)
        return {frame=obj.frame,exists=false,lifetime="missing",epoch=obj.epoch,
            identity=obj.identity,handle=obj.handle,replaced=false}
    end
    function h.start()
        h.token=assert(q:requestProp(t,"bag"))
        equal("single",nil,q:requestProp(t,"bag"))
        return h.token
    end
    function h.ready()
        reply.status,reply.handle,reply.identity="ready",obj.handle,obj.identity
    end
    function h.parent()
        obj.parent,obj.parentIdentity=owner.handle,owner.identity
    end
    function h.step(cancel)
        obj.frame+=1
        return q:pollProp(t,h.token,cancel)
    end
    function h.drain()
        for _=1,4 do equal("counting","retiring",h.step()) end
        equal("repeated","retiring",q:pollProp(t,h.token))
        equal("done","empty",h.step())
        equal("stale","stale",h.step())
        equal("capacity",0,q.queue.propCount)
        equal("one-release",1,h.releases)
        equal("one-delete",1,h.deletes)
    end
    return q,t,h,obj,reply
end

test("async-prop-life",function()
    local q,t,h,o=setup()
    h.start()
    equal("waiting","pending",h.step())
    equal("pinned",0,h.releases)
    h.ready()
    equal("owned","owned",h.step())
    equal("same-frame","owned",q:pollProp(t,h.token))
    equal("attach","attaching",h.step())
    equal("wait-parent","attaching",h.step())
    h.parent()
    equal("readback","attached",h.step())
    equal("deny-stale","stale",q:pollProp(t,{},true))
    equal("deny-untagged",false,q:detach(t))
    equal("no-cancel","attached",h.step())
    equal("detach","detaching",h.step(true))
    equal("wait-free","detaching",h.step())
    equal("no-early-delete",0,h.deletes)
    o.parent=false
    equal("detached","owned",h.step())
    equal("delete","retiring",h.step())
    h.drain()
    equal("one-attach",1,h.attaches)
    equal("one-detach",1,h.detaches)
end)

test("async-prop-cancel",function()
    local q,t,h=setup()
    h.start()
    equal("cancelled","pending",h.step(true))
    equal("held",1,q.queue.propCount)
    equal("no-release",0,h.releases)
    h.ready()
    equal("late","owned",h.step())
    equal("cleanup","retiring",h.step())
    h.drain()
    equal("no-attachment",0,h.attaches+h.detaches)
end)

test("async-prop-mid-attach",function()
    local q,t,h,o=setup()
    h.start()
    h.ready()
    equal("owned","owned",h.step())
    equal("issued","attaching",h.step())
    equal("cancel","attaching",h.step(true))
    equal("wait-for-proof",0,h.detaches+h.deletes)
    h.parent()
    equal("late-parent","attached",h.step())
    equal("detach-only","detaching",h.step())
    o.parent=false
    equal("detached","owned",h.step())
    equal("delete","retiring",h.step())
    h.drain()
    equal("one-attach",1,h.attaches)
    equal("one-detach",1,h.detaches)
end)

for _,mode in ipairs({"cleanup-world","cleanup-alias"}) do
    test("async-prop-"..mode,function()
        local q,t,h,o=setup()
        h.start()
        h.ready()
        equal("owned","owned",h.step(true))
        equal("delete","retiring",h.step())
        for _=1,4 do equal("counting","retiring",h.step()) end
        local calls=0
        local read=h.propAbsence
        function h.propAbsence(...)
            calls+=1
            local sample=read(...)
            sample.identity="another"
            return sample
        end
        if mode=="cleanup-world" then q.field.tracker.world.physicalEpoch={} end
        equal("hold","held",h.step())
        equal("never-repeat",false,q:close())
        equal("safe-reads",if mode=="cleanup-world" then 0 else 1,calls)
        equal("charged",1,q.queue.propCount)
        equal("single",1,h.deletes)
    end)
end

test("async-prop-close",function()
    local q,t,h,o=setup()
    h.start()
    equal("pending",false,q:close())
    h.ready()
    equal("owned",false,q:close())
    for _=1,5 do o.frame+=1 equal("draining",false,q:close()) end
    o.frame+=1
    equal("closed",true,q:close())
    equal("closed-again",true,q:close())
    equal("one-delete",1,h.deletes)
    equal("no-attach",0,h.attaches)
    equal("no-new",nil,q:requestProp(t,"bag"))
end)

test("async-prop-failed",function()
    local q,t,h,o,r=setup()
    local old=h.start()
    r.status,r.noEntity="failed",true
    equal("empty","empty",h.step())
    equal("no-delete",0,h.deletes)
    equal("one-release",1,h.releases)
    equal("free",0,q.queue.propCount)
    r.status,r.noEntity="pending",nil
    h.start()
    equal("no-replay","stale",q:pollProp(t,old,true))
    equal("no-repoll",1,h.reads)
    h.ready()
    equal("new-result","owned",h.step())
    equal("new-authority","attaching",h.step())
end)

test("async-prop-refused",function()
    local q,t,h=setup()
    h.submitProp=function() return false end
    equal("no-request",nil,q:requestProp(t,"bag"))
    equal("released",0,q.queue.propCount)
    h.submitProp=function() error("uncertain") end
    equal("no-retry",nil,q:requestProp(t,"bag"))
    equal("charged",1,q.queue.propCount)
    equal("held",false,q:close())
end)

for _,mode in ipairs({"stale","release","parent","replacement","world","model","ambiguous"}) do
    test("async-prop-"..mode,function()
        local q,t,h,o,r=setup()
        h.start()
        h.ready()
        if mode=="stale" then r.token={}
        elseif mode=="world" then q.field.tracker.world.physicalEpoch={}
        elseif mode=="model" then o.model="different"
        elseif mode=="release" then h.lost=true
        elseif mode=="ambiguous" then r.status="failed"
        else
            equal("owned","owned",h.step())
            if mode=="parent" then
                equal("requested","attaching",h.step())
                h.parent()
                o.parentIdentity="replacement"
            else o.identity="new-generation" end
        end
        equal("unverified","held",h.step())
        equal("no-retry",false,q:close())
        equal("charged",1,q.queue.propCount)
        equal("safe",0,h.deletes+h.detaches)
        equal("no-repeat",if mode=="parent" then 1 else 0,h.attaches)
        equal("released",if mode=="release" or mode=="parent" or mode=="replacement" then 1 else 0,h.releases)
        if mode=="world" then equal("no-read",0,h.reads) end
    end)
end

for _,mode in ipairs({"collision","duplicate"}) do
    test("async-prop-"..mode,function()
        local _,_,host,obj,reply=setup()
        local field,t,_,u=bound(populated(),host,2)
        local q=Wardrobe.new(field,2)
        obj.epoch=field.tracker.epoch
        function host.submitProp(ticket) return if mode=="collision" or ticket==t then 7 else 8 end
        function host.propResult(_,id,token)
            reply.token,reply.request=token,id
            return reply
        end
        function host.propEvidence() return obj end
        function host.releasePropRequest() return true end
        local a=assert(q:requestProp(t,"bag"))
        local b=q:requestProp(u,"bag")
        if mode=="duplicate" then
            host.ready()
            equal("first","owned",q:pollProp(t,a))
            equal("second","held",q:pollProp(u,b))
        else equal("refused",nil,b) end
        equal("both-held",2,q.queue.propCount)
        equal("first-blocked","held",q:pollProp(t,a))
        equal("no-delete",false,q:close())
        equal("untouched",0,host.deletes+host.attaches+host.detaches)
    end)
end
end
