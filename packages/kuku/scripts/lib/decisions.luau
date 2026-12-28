local Records = require("@/records")
local Sources = require("@/sources")
local Events = require("@/events")
local Factions = require("@/factions")
local Graph = require("@/graph")
local D = {}
local function unit(x) return type(x) == "number" and x >= 0 and x <= 1 end
local function q(x) return math.floor(x * 1000000 + 0.5) end
local function seconds(x) return Records.integer(x) and x > 0 and x <= 86400 end

function D.curve(c,x)
    if not unit(x) then return nil end
    if c.curve == "linear" then return x end
    if c.curve == "smooth" then return x*x*(3-2*x) end
    if c.curve == "threshold" and unit(c.threshold) then return if x >= c.threshold then 1 else 0 end
end

function D.score(factors, inputs)
    local total, sum, trace = 0,0,{}
    for _, c in ipairs(factors) do
        if not Records.id(c.input) or type(c.weight) ~= "number" or not (c.weight >= 0 and c.weight < math.huge)
            or not D.curve(c,0) or (c.fallback ~= nil and not unit(c.fallback)) then return nil,"invalid-factor" end
        local v = inputs[c.input]
        if v == nil and c.unknown == "defer" then return nil,"unknown-" .. c.input end
        if v == nil then v = c.fallback end
        if v ~= nil then
            local response = D.curve(c,v)
            if not response then return nil,"invalid-value" end
            local contribution = c.weight * response
            total += c.weight
            sum += contribution
            trace[c.input] = {input=v, response=response, contribution=contribution, fallback=inputs[c.input]==nil}
        end
    end
    if not (total > 0 and total < math.huge) then return nil,"invalid-total" end
    return q(sum / total)/1000000,trace
end

function D.choose(candidates, policy, incumbent, now, random)
    local best, options, sum = 0,{},0
    if incumbent and now < incumbent.sinceMs + policy.commitment.minimumSeconds*1000 then return nil end
    local minimum = q(policy.selection.minimumScore)
    if incumbent then minimum = math.max(minimum,q(incumbent.score or 1)+q(policy.commitment.switchMargin)+1) end
    for _, option in ipairs(candidates) do best = math.max(best,q(option.score)) end
    local floor = math.max(1,minimum,best-q(policy.selection.scoreMargin))
    for _, option in ipairs(candidates) do
        if q(option.score) >= floor then table.insert(options,option) sum += q(option.score) end
    end
    table.sort(options,function(a,b)
        if not policy.variation.enabled and a.score ~= b.score then return a.score > b.score end
        return a.key < b.key
    end)
    if #options < 2 or not policy.variation.enabled then return options[1] end
    local draw, cumulative = random(),0
    for _, option in ipairs(options) do
        cumulative += q(option.score)
        if cumulative > draw * sum then return option end
    end
end

function D.valid(p, catalog)
    local interval, c, s = p.evaluationIntervalSeconds,p.commitment,p.selection
    if not Records.id(p.id) or not Records.integer(p.revision) or p.revision < 1 or p.schemaVersion ~= 1
        or not seconds(interval[1]) or not seconds(interval[2]) or interval[1]>interval[2]
        or not Records.integer(p.maxCandidates) or p.maxCandidates<1 or p.maxCandidates>32
        or not seconds(c.minimumSeconds) or not seconds(c.retryBackoffSeconds) or not seconds(c.cooldownSeconds)
        or not unit(c.switchMargin) or not unit(s.minimumScore) or not unit(s.scoreMargin)
        or s.mode ~= "weighted_shortlist" or type(p.variation.enabled) ~= "boolean"
        or not Records.list(p.decisionTypes) or #p.decisionTypes < 1 then return false end
    local seen = {}
    for _, action in ipairs(p.decisionTypes) do
        local def = catalog[action.eventDefinitionId]
        if not Records.id(action.id) or seen[action.id] or not seconds(action.requestTtlSeconds)
            or not def or def.id ~= action.eventDefinitionId or def.revision ~= action.eventDefinitionRevision
            or not Graph.build(def,{factionId="f",territoryId="t",spotId="s"},{},"offscreen")
            or not Records.list(action.considerations) then return false end
        seen[action.id] = true
        local values = {}
        for _,factor in ipairs(action.considerations) do values[factor.input] = 1 end
        if not D.score(action.considerations,values) then return false end
    end
    return true
end

local function observation(o,now)
    return type(o)=="table" and unit(o.value) and unit(o.confidence) and Records.id(o.source)
        and Records.integer(o.at) and o.at<=now and Records.integer(o.expires) and o.expires>o.at
end

function D.snapshot(state,id,d)
    local now = state.clock.worldTimeMs
    local view = {self=id, now=now, territories={}, commitments={}, events={}, inputs={}, freshness={},
        history=d.history, relationships={}}
    for key, o in pairs(d.observations) do
        local known = observation(o,now) and now < o.expires and o.confidence>0
        view.freshness[key] = {source=o.source,ageMs=now-o.at,confidence=o.confidence,expires=o.expires,known=known}
        if known then
            view.inputs[key] = o.value
            if o.subject then view.relationships[o.subject] = o.value end
        end
    end
    for area, owner in pairs(state.owners) do
        if owner==id then
            local site = state.records[area].data
            view.territories[area] = {spots=site.activitySpots,schedule=site.schedule,free=0}
        end
    end
    for member,row in pairs(state.records) do
        local data = row.data
        local home = view.territories[data.homeTerritoryId]
        if row.kind=="resident" and home and data.status=="eligible" and not data.claim and data.factionId==id
            and not Events.fighting(state,member) then
            home.free += 1
        end
    end
    for key, event in pairs(state.eventClaims.instances) do
        if not event.terminal and (event.faction==id or view.territories[event.area]) then
            view.events[key] = {area=event.area,kind=event.graph.id,state=event.state}
        end
    end
    for key, c in pairs(state.commitments) do
        if c.factionId==id then view.commitments[key]=c end
    end
    return view
end

function D.evaluate(state,id,d)
    local v = D.snapshot(state,id,d)
    local p, all, eligible = d.policy,{},{}
    local trace = {at=v.now, revision=state.worldRevision,freshness=v.freshness,options={},choice="wait"}
    local incumbent, current
    for key,c in pairs(v.commitments) do
        if not current or key<current then current,incumbent=key,c end
    end
    for area,site in pairs(v.territories) do
        for _,action in ipairs(p.decisionTypes) do
            local def = d.catalog[action.eventDefinitionId]
            local spots = if table.find(def.parameters,"spotId") then site.spots else {{id="route"}}
            for _,spot in ipairs(spots) do
                local key = action.id .. "/" .. area .. "/" .. spot.id
                table.insert(all,{key=key,area=area,site=site,spot=spot,action=action,def=def})
            end
        end
    end
    table.sort(all,function(a,b) return a.key<b.key end)
    local cursor = d.cursor
    for _=1,math.min(#all,p.maxCandidates) do
        cursor = cursor % #all + 1
        local a = all[cursor]
        local spot,inputs = a.spot,table.clone(v.inputs)
        local needed = if spot.requiresPartner then 2 else 1
        local free = 0
        for i in ipairs(spot.slots or {}) do
            if not state.eventClaims.seats[a.area .. "/" .. spot.id .. "/" .. i] then free+=1 end
        end
        if spot.capacity then inputs.spotAvailability=free/spot.capacity end
        local info = {key=a.key, cooldownUntil=d.cooldowns[a.key]}
        if incumbent and incumbent.key==a.key then info.reason="committed"
        elseif info.cooldownUntil and v.now<info.cooldownUntil then info.reason="cooldown"
        elseif spot.capacity and free<needed then info.reason="seats"
        elseif a.site.free<needed then info.reason="members"
        elseif spot.objectId then info.reason="unverified-object"
        else
            local score,details = D.score(a.action.considerations,inputs)
            if score then
                a.score,info.score,info.factors = score,score,details
                table.insert(eligible,a)
            else info.reason=details end
        end
        table.insert(trace.options,info)
    end
    local selection = d.selection
    local winner = D.choose(eligible,p,incumbent,v.now,function()
        selection,trace.draw = Sources.draw(selection)
        return trace.draw
    end)
    if winner then trace.choice,trace.score=winner.key,winner.score end
    return winner,trace,cursor,selection,current
end

function D.command(state, id, op, options)
    local cmd=Events.command(state,op,id,options)
    cmd.action,cmd.at="decision",state.clock.worldTimeMs
    return cmd
end

local function save(nextState,id,d)
    local map=table.clone(nextState.pendingDecisions)
    map[id]=table.freeze(d)
    nextState.pendingDecisions=table.freeze(map)
end

function D.plan(base,cmd,nextState,counters,streams,support)
    local id,now=cmd.id,base.clock.worldTimeMs
    if cmd.at~=now then return nil,"stale-time" end
    local old=base.pendingDecisions[id]
    if not Factions.find(base,id) then return nil,"unknown-faction" end
    if cmd.op=="configure" then
        if old and old.pending then return nil,"pending-request" end
        local ok,valid=pcall(D.valid,cmd.policy,cmd.catalog)
        if not ok or not valid then return nil,"invalid-policy" end
        local n=0
        for _ in pairs(base.pendingDecisions) do n+=1 end
        local d=if old then table.clone(old) else {cursor=0,observations=table.freeze({}),cooldowns=table.freeze({}),
            selection=streams.selection,timing=streams.timing,maxAgeMs=0,version=1}
        if not old then
            streams.selection=Sources.draw(streams.selection)
            streams.timing=Sources.draw(streams.timing)
        end
        d.policy,d.catalog,d.due=cmd.policy,cmd.catalog,now+n*250
        save(nextState,id,d)
        return {}
    end
    if not old then return nil,"missing-policy" end
    local d=table.clone(old)
    if cmd.op=="observe" then
        local obs=table.clone(old.observations)
        for key,o in pairs(cmd.observations) do
            if not Records.id(key) or not observation(o,now) then return nil,"bad-observation" end
            obs[key]=o
        end
        d.observations=table.freeze(obs)
        d.due=math.min(d.due,now)
    elseif cmd.op=="evaluate" then
        if d.pending then return nil,"pending-request" end
        if now<(d.retry or 0) then return nil,"backoff" end
        local winner,trace,cursor,selection,preempt=D.evaluate(base,id,d)
        d.trace=Records.capture(trace)
        if not d.trace then return nil,"trace-capacity" end
        d.cursor,d.selection,d.maxAgeMs=cursor,selection,math.max(d.maxAgeMs,now-d.due)
        local interval=d.policy.evaluationIntervalSeconds
        local roll
        d.timing,roll=Sources.draw(d.timing)
        d.due=now+1000*interval[1]+math.floor(roll*1000*(interval[2]-interval[1]))
        if winner then
            local parameters={factionId=id,territoryId=winner.area}
            if winner.spot.capacity then parameters.spotId=winner.spot.id end
            local r=table.freeze(Events.request(base,winner.def,table.freeze(parameters),{key=winner.key,decisionOwner=id,
                preempt=preempt,score=winner.score,ttlMs=winner.action.requestTtlSeconds*1000}))
            local edits,issue=Events.plan(base,Events.command(base,"submit",r.requestId,
                {request=r,definition=winner.def}),nextState,counters,streams,support)
            if not edits then return nil,issue end
            d.pending=r.requestId
        end
    else return nil,"invalid-decision" end
    save(nextState,id,d)
    return {}
end

-- Receipt reconciliation runs in the same commit as admission or termination.
function D.feedback(state,base)
    local changed={}
    for key,row in pairs(state.receipts) do
        if row~=base.receipts[key] and row.request.decisionOwner then table.insert(changed,key) end
    end
    table.sort(changed)
    for _,key in ipairs(changed) do
        local row=state.receipts[key]
        local id=row.request.decisionOwner
        local old=state.pendingDecisions[id]
        if not old then continue end
        local d=table.clone(old)
        local c=d.policy.commitment
        local now=state.clock.worldTimeMs
        if row.settled then
            local event=state.eventClaims.instances[row.instanceId]
            local status=if event then event.state else row.status
            d.history=table.freeze({status=status,reason=row.reason,at=now,key=row.request.key})
            if d.pending==key then d.pending=nil end
            if status=="completed" then
                local cooldowns=table.clone(d.cooldowns)
                cooldowns[row.request.key]=event.finishedMs+c.cooldownSeconds*1000
                d.cooldowns=table.freeze(cooldowns)
                d.due=now
            else
                d.retry=now+c.retryBackoffSeconds*1000
                d.due=d.retry
            end
        elseif row.status=="accepted" then
            d.pending=nil
            d.due=math.max(d.due,now)
        end
        if row.status~=d.status or row.settled or old.pending~=d.pending then
            d.status=row.status
            save(state,id,d)
        end
    end
end

function D.validate(state)
    for id,d in pairs(state.pendingDecisions) do
        assert(Factions.find(state,id) and d.version==1 and D.valid(d.policy,d.catalog))
        assert(Records.integer(d.cursor) and Records.integer(d.due) and Records.integer(d.maxAgeMs))
        for _,stream in ipairs({d.selection,d.timing}) do
            assert(stream.version==1 and Records.integer(stream.state) and stream.state>0 and stream.state<2147483647)
        end
        for _,o in pairs(d.observations) do assert(observation(o,state.clock.worldTimeMs)) end
        for _,deadline in pairs(d.cooldowns) do assert(Records.integer(deadline)) end
        if d.pending then
            local row=state.receipts[d.pending]
            assert(row and not row.settled and row.request.parameters.factionId==id)
        end
    end
end

function D.pump(world,budget)
    local state,queue=world.state,{}
    local now=state.clock.worldTimeMs
    local first=state.receipts[string.format("request_%04d",(state.counters.retiredRequest or 0)+1)]
    if budget>0 and first and first.settled and first.request.decisionOwner and not
        (first.instanceId and (state.eventClaims.instances[first.instanceId].conflictId or
        state.eventClaims.physical[first.instanceId .. "/finish/1/1"])) then
        local ok,issue=world:apply(Events.command(state,"compact","prefix",{through=first.request.requestSeq}))
        if not ok then return 0,issue end
        state=world.state
    end
    for id,d in pairs(state.pendingDecisions) do
        if not d.pending and now>=math.max(d.due,d.retry or 0) then table.insert(queue,id) end
    end
    table.sort(queue,function(a,b)
        local x,y=state.pendingDecisions[a].due,state.pendingDecisions[b].due
        return x<y or (x==y and a<b)
    end)
    local count=0
    for _,id in ipairs(queue) do
        if count>=budget then break end
        local ok,issue=world:apply(D.command(world.state,id,"evaluate"))
        if not ok then return count,issue end
        count+=1
    end
    return count
end
return table.freeze(D)
