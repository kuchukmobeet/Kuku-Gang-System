-- Synthetic physical observations, real Kuku checkpoint banks and transport.
return function(test,equal,Slots,memoryStore,harness,populated,a)
    local function monitor(slots,t)
        local host={current={process={},instance={},generation=5,story="story-A",ready=true,
            loading=false,fresh=true,frame=90}}
        function host.sample()
            if host.lost then error("no host") end
            return host.current
        end
        function host.retirement() return host.event end
        function host.replace()
            local origin=host.current
            host.current=table.clone(origin)
            host.current.instance={}
            host.current.frame=1
            host.event={process=origin.process,retired=origin.instance,successor=host.current.instance,
                entitiesGone=true,requestsGone=true}
        end
        local guard=assert(slots:watchTransition(t,host))
        function host.resume()
            equal("first-ready",false,guard:step())
            equal("same-frame",false,guard:step())
            host.current.frame+=1
            assert(guard:step())
            equal("one-use",false,guard:step())
        end
        return host,guard
    end

    local function fixture()
        local w=populated()
        local store=memoryStore()
        local slots=Slots.new(store)
        slots:activate(w,"Harbor",nil,0,"new")
        assert(slots:scan())
        assert(slots:flush())
        local n,t=harness(w)
        local h,g=monitor(slots,t)
        local ticket=n.allocate(1)[1]
        n.results[1]={2,a}
        return slots,store,n,t,h,g,ticket
    end

    test("manual-fence",function()
        local w=populated()
        local slots=Slots.new(memoryStore())
        slots:activate(w,"Harbor",nil,0,"new")
        local n,t=harness(w)
        equal("missing-provider",nil,slots:watchTransition(t,nil))
        local ticket=n.allocate(1)[1]
        slots:suspend()
        assert(slots:resume())
        equal("logical-only",true,w.physicalBlocked)
        equal("no-poll",nil,t:poll(ticket))
        equal("sealed",true,t.sealed)
        local _,new=harness(w)
        equal("fresh-blocked",false,new:current())
        equal("no-native",0,n.reads+n.releases+n.deletes+n.writes)
    end)

    test("boundary-shared-ledger",function()
        local slots,_,n,t,h,g,ticket=fixture()
        local other=n.allocate(1,{submit=function() return true end})[1]
        assert(other and other~=ticket)
        h.replace()
        g:step()
        g:step()
        h.current.frame+=1
        for _=1,2 do
            local ok,why=g:step()
            equal("blocked",false,ok)
            equal("reason","retirement-failed",why)
        end
        equal("both-held",2,t.ledger.count)
        equal("original-ticket",ticket,t.guard.requests[ticket.memberId].ticket)
        equal("other-ticket",other,t.ledger.bindings[other.memberId].ticket)
        equal("same-world",t.world,slots.world)
        equal("no-native",0,n.reads+n.releases+n.deletes+n.writes)
    end)

    test("boundary-rearm",function()
        local slots,store,_,old,h,first=fixture()
        h.replace()
        first:step()
        h.resume()
        local previous=h.event
        local n,t=harness(slots.world)
        local second=assert(slots:watchTransition(t,h))
        local ticket=n.allocate(1)[1]
        assert(ticket)
        h.replace()
        h.current.generation+=1
        local correct=h.event
        h.event=previous
        second:step()
        second:step()
        h.current.frame+=1
        local ok,why=second:step()
        equal("no-replay",false,ok)
        equal("stale-receipt","waiting-for-teardown",why)
        equal("still-held",1,t.ledger.count)
        equal("different-watcher",false,first:step())
        h.event=correct
        h.current.frame+=1
        assert(second:step())
        equal("fresh-session",false,slots.world.state.sessionId==t.session)
        equal("both-discarded",true,old.discarded and t.discarded)
        equal("released",0,t.ledger.count)
        equal("no-old-io",0,n.reads+n.releases+n.deletes+n.writes)
        equal("no-autosave",1,store.writes)
    end)

    test("boundary-during-write",function()
        local slots,_,n,t,h,g,ticket=fixture()
        assert(t:poll(ticket))
        equal("write-interrupted",false,t:write(ticket,function()
            h.replace()
            return true
        end))
        equal("suspended",true,slots.suspended)
        equal("sealed",true,t.sealed)
        equal("held",1,t.ledger.count)
        h.resume()
        equal("stale",false,t:write(ticket,n.apply))
        equal("no-replay",0,n.writes+n.deletes)
        equal("released-once",1,n.releases)
    end)

    for _,mode in ipairs({"missing","other-process","other-origin","other-successor","entities","requests"}) do
        test("boundary-"..mode,function()
            local slots,store,n,t,h,g,ticket=fixture()
            h.replace() -- a same-save reload can leave generation unchanged
            equal("break-before-read",false,t:write(ticket,n.apply))
            equal("sealed",true,t.sealed)
            local event=h.event
            h.event=table.clone(event)
            if mode=="missing" then h.event=nil
            elseif mode=="other-process" then h.event.process={}
            elseif mode=="other-origin" then h.event.retired={}
            elseif mode=="other-successor" then h.event.successor={}
            elseif mode=="entities" then h.event.entitiesGone=false
            else h.event.requestsGone=false end
            g:step()
            h.current.frame+=1
            local ok,why=g:step()
            equal("no-proof",false,ok)
            equal("wait","waiting-for-teardown",why)
            equal("no-resume",false,slots:resume())
            equal("no-open",false,slots:open("harbor"))
            equal("no-create",false,slots:create("Other"))
            equal("held",1,t.ledger.count)
            equal("no-boolean",false,t:confirmTeardown(t.session,true))
            h.event=event
            h.current.frame+=1
            assert(g:step())
            equal("released",0,t.ledger.count)
            equal("old-io",0,n.reads+n.releases+n.deletes+n.writes)
            equal("no-save",1,store.writes)
            equal("recovered",false,slots.world.physicalBlocked)
        end)
    end

    for _,mode in ipairs({"dirty","unreadable","changed","nested","wrong-story","rollback","process","race"}) do
        test("boundary-"..mode,function()
            local slots,store,n,t,h,g=fixture()
            local before=slots.world
            if mode=="dirty" then before:advance(0.5,true) end
            h.current.loading=true
            g:step()
            h.current.loading=false
            h.replace()
            if mode=="unreadable" then store.mode="unreadable"
            elseif mode=="changed" then
                local copy=table.clone(store.values[store.last])
                copy.name="Changed"
                store.values[store.last]=copy
            elseif mode=="wrong-story" then h.current.story="story-B"
            elseif mode=="rollback" then h.current.generation=4
            elseif mode=="process" then h.current.process={}
            elseif mode=="race" then
                local get=store.get
                store.get=function(key)
                    h.replace()
                    return get(key)
                end
            end
            g:step()
            if mode=="nested" then h.replace() end
            h.current.frame+=1
            equal("never-activate-"..mode,false,g:step())
            equal("still-suspended",true,slots.suspended)
            equal("same-world",before,slots.world)
            equal("no-discard",1,t.ledger.count)
            equal("no-writes",1,store.writes)
            equal("no-native",0,n.reads+n.releases+n.deletes+n.writes)
            equal("locked",false,slots:resume())
        end)
    end

    for _,mode in ipairs({"save","stale","missing","reading","regression"}) do
        test("signal-"..mode,function()
            local slots,_,n,t,h,g=fixture()
            if mode=="save" then h.current.generation+=1
            elseif mode=="stale" then h.current.fresh=false
            elseif mode=="missing" then h.lost=true
            elseif mode=="reading" then h.current.loading=true
            else h.current.frame-=1 end
            equal("detected",false,g:step())
            equal("suspended",true,slots.suspended)
            h.current.fresh,h.current.loading,h.lost=true,false,false
            h.current.frame+=2
            equal("same-world",false,g:step())
            equal("held",1,t.ledger.count)
            equal("offline",0,n.reads+n.releases+n.deletes+n.writes)
        end)
    end
    return monitor
end
