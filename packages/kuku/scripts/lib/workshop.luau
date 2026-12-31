local Samples=require("@/samples")
local Catalog=require("@/catalog")
local Territories=require("@/territories")
local Factions=require("@/factions")
local Members=require("@/members")
local D=require("@/decisions")
local Events=require("@/events")
local Graph=require("@/graph")
local Conflicts=require("@/conflicts")
local Placement=require("@/placement")
local Workshop={}

local function copy(v)
    if type(v)~="table" then return v end
    local t={}
    for k,x in pairs(v) do t[k]=copy(x) end
    return t
end
local function slider(ui,label,t,key,lo,hi,integer)
    local fn=if integer then ui.slider_int else ui.slider_float
    if not fn then return end
    local value,changed=fn(label,t[key],lo,hi)
    if changed then t[key]=value end
end
local function toggle(ui,label,t,k)
    if ui.button(label .. (if t[k] then " ON" else " OFF")) then t[k]=not t[k] end
end
local function name(self,ui,d,label)
    local alphabet=" ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-"
    self.character=self.character or 2
    slider(ui,"Character "..label,self,"character",1,#alphabet,true)
    local ch=alphabet:sub(self.character,self.character)
    if ui.button("Append ["..ch.."] "..label) and #d.name<64 then d.name..=ch end
    if ui.button("Backspace "..label) then d.name=d.name:gsub("[\1-\127\194-\244][\128-\191]*$","") end
end

local function references(ui,state,id)
    for key,row in pairs(state.records) do
        if table.find(row.refs,id) then ui.text("Referenced by "..key) end
    end
end

function Workshop.cancel(self)
    local preview=self.preview
    if preview then
        for _,t in ipairs(preview.tickets) do preview.ledger:update(t,"departed") end
        self.preview=nil
    end
end

function Workshop.tick(self)
    if self.preview and self.ticks>=self.preview.deadline then
        Workshop.cancel(self)
        self.issue="preview-timeout"
    end
end

function Workshop.faction(self,ui)
    local d=self.draft
    name(self,ui,d,"faction")
    references(ui,self.view,d.id)
    local total=0
    for _,m in ipairs(d.models) do if m.verification~="unavailable" then total+=m.weight end end
    for i,m in ipairs(d.models) do
        local share=if total>0 and m.verification~="unavailable" then m.weight/total else 0
        ui.text(string.format("%s share %.1f%% / default %s",m.model,100*share,m.defaultLookId))
        for _,look in ipairs(m.looks) do
            local key=m.model.."/"..look.id
            ui.text(key.." / "..(look.verification or "untested").." / "..look.kind.." / "..(look.variation or "base"))
            if look.verification~="unavailable" then
                slider(ui,"Look weight "..key,look,"weight",0,100)
                if ui.button("Use default "..key) then m.defaultLookId=look.id end
            end
        end
        if #d.models>1 and ui.button("Remove "..m.model) then table.remove(d.models,i) break end
    end
    for _,def in ipairs({Samples.faction,Factions.builtins.tideworks,Factions.builtins.ember_lane}) do
        local m=def.models[1]
        local found=false
        for _,item in ipairs(d.models) do if item.model==m.model then found=true end end
        if not found and ui.button("Add model "..m.model) then table.insert(d.models,copy(m)) end
    end
    if ui.button("Reset faction") then self.draft=copy(self.originalDraft) end
    local ok,why=Catalog.compile(d)
    if not ok then ui.text(why) end
    return ok~=nil
end

local function coordinates(ui,label,p)
    for i,axis in ipairs({"X","Y","Z"}) do slider(ui,label.." "..axis,p,i,-8192,8192) end
end
local function move(d)
    local origin=d.boundary.center
    local before=table.clone(origin)
    return function()
        local function shift(p)
            if p then for i=1,3 do p[i]+=origin[i]-before[i] end end
        end
        d.boundary.minZ+=origin[3]-before[3]
        d.boundary.maxZ+=origin[3]-before[3]
        shift(d.roaming.center)
        for _,list in ipairs({d.spawnAnchors,d.activitySpots,d.objects or {}}) do
            for _,item in ipairs(list) do
                shift(item.position)
                for _,slot in ipairs(item.slots or {}) do shift(slot.position) shift(slot.approach) end
            end
        end
        for _,r in ipairs(d.routes or {}) do for _,p in ipairs(r.points) do shift(p.position) end end
    end
end

local function items(ui,list,label,template)
    local function duplicate(item)
        local n=1
        local used={}
        for _,old in ipairs(list) do used[old.id]=true end
        while used[label.."_"..n] do n+=1 end
        local nextItem=copy(item)
        nextItem.id=label.."_"..n
        table.insert(list,nextItem)
    end
    if ui.button("Add "..label) then duplicate(template) end
    for i,item in ipairs(list) do
        local k=label.." "..item.id
        if ui.button("Duplicate "..k) then duplicate(item) break end
        if ui.button("Remove "..k) then table.remove(list,i) break end
        if item.points then
            for j,p in ipairs(item.points) do
                local id=k.." "..j
                coordinates(ui,id,p.position)
                p.headingRadians=p.headingRadians or 0
                p.waitSeconds=p.waitSeconds or 0
                slider(ui,id.." radians",p,"headingRadians",0,6.28)
                slider(ui,id.." wait s",p,"waitSeconds",0,120)
            end
            for _,style in ipairs({"loop","reverse","stop"}) do
                if ui.button(k.." "..style) then item.style=style end
            end
        else
            coordinates(ui,k,item.position)
            item.headingRadians=item.headingRadians or 0
            slider(ui,k.." radians",item,"headingRadians",0,6.28)
            if label=="anchor" then slider(ui,k.." capacity",item,"capacity",1,32,true)
            else
                ui.text(k.." capacity "..item.capacity)
                if ui.button(k.." "..item.type) then
                    item.requiresPartner=not item.requiresPartner
                    item.type=if item.requiresPartner then "conversation" else "rest"
                end
                for j,s in ipairs(item.slots or {}) do
                    if s.approach then
                        coordinates(ui,k.." approach "..j,s.approach)
                        coordinates(ui,k.." seat "..j,s.position)
                        slider(ui,k.." facing "..j,s,"headingRadians",0,6.28)
                    elseif ui.button("Align "..k.." slot "..j) then
                        s.unaligned=nil
                        s.position,s.approach=table.clone(item.position),table.clone(item.position)
                        s.headingRadians=item.headingRadians
                    else ui.text("Slot "..j.." / approach unverified") end
                end
            end
        end
    end
end

function Workshop.territory(self,ui)
    local d=self.draft
    local b,p=d.boundary,d.population
    name(self,ui,d,"territory")
    local shift=move(d)
    coordinates(ui,"Center",b.center)
    shift()
    slider(ui,"Minimum Z",b,"minZ",-1000,2000)
    slider(ui,"Maximum Z",b,"maxZ",-1000,2000)
    slider(ui,"Enter distance",p,"activationDistance",1,1000)
    slider(ui,"Exit distance",p,"deactivationDistance",1,1200)
    slider(ui,"Pause minimum s",d.roaming.pauseSeconds,1,0,120)
    slider(ui,"Pause maximum s",d.roaming.pauseSeconds,2,0,120)
    d.windows,d.routes=d.windows or {},d.routes or {}
    if ui.button("Add schedule") then
        table.insert(d.windows,{profile="day",startMinute=480,endMinute=1080,target=p.target})
    end
    for i,w in ipairs(d.windows) do
        slider(ui,"Start minute "..i,w,"startMinute",0,1439,true)
        slider(ui,"End minute "..i,w,"endMinute",0,1439,true)
        ui.text("Schedule "..i.." / "..w.profile)
        for _,profile in ipairs({"day","quiet","normal","busy"}) do
            if ui.button("Schedule "..i.." "..profile) then w.profile=profile end
        end
        slider(ui,"Scheduled target "..i,w,"target",p.min or 0,p.max,true)
        if ui.button("Remove schedule "..i) then table.remove(d.windows,i) break end
    end
    local center=b.center
    local function point() return {position=table.clone(center),headingRadians=0} end
    local anchor,spot=copy(Samples.area.spawnAnchors[1]),copy(Samples.area.activitySpots[1])
    anchor.position,spot.position=table.clone(center),table.clone(center)
    items(ui,d.spawnAnchors,"anchor",anchor)
    items(ui,d.routes,"route",{points={point(),point()},style="reverse"})
    items(ui,d.activitySpots,"spot",spot)
    if ui.button("Bounded wander") then d.roaming.mode,d.roaming.radius,d.roaming.routeId="bounded_wander",b.radius/2,nil end
    if ui.button("Stay at activity spots") then d.roaming.mode,d.roaming.routeId="stationary",nil end
    for _,r in ipairs(d.routes) do
        if ui.button("Follow "..r.id) then d.roaming.mode,d.roaming.routeId="route",r.id end
    end
    if ui.button("Reset territory") then self.draft=copy(self.originalDraft) Workshop.cancel(self) return end
    local capacity,overlaps=Territories.warnings(self.view,d)
    local peak=p.target
    if p.composition or self.view.mappings[d.id] then
        ui.text("Fixed roster / scheduled targets inactive")
    else
        for _,w in ipairs(d.windows) do peak=math.max(peak,w.target) end
    end
    ui.text("Anchor capacity "..capacity.." / Target "..p.target.." / cap "..p.max..
        " / shortage "..math.max(0,p.target-capacity))
    if capacity<peak then
        ui.text("Insufficient anchor capacity")
        ui.text("Peak shortage "..(peak-capacity))
    end
    local usage=self.world:placementUsage(self.view.sessionId)
    if usage then
        ui.text("Global slots "..usage.count.." / "..usage.limit.." / free "..(usage.limit-usage.count)..
            " / dispatched "..usage.dispatched)
        ui.text("Active "..usage.active.." / pending "..usage.pending.." / retiring "..usage.retiring..
            " / uncertain "..usage.uncertain)
    else ui.text("Global slots unavailable") end
    for _,id in ipairs(overlaps) do ui.text("Activation overlaps "..id) end
    local def,why=Territories.compile(d,Factions.find(self.view,d.factionId))
    if not def then ui.text(why) return end
    local total,claimed=0,0
    for _,row in pairs(self.view.records) do
        if row.kind=="resident" and row.data.status=="eligible" then
            total+=1
            if row.data.claim then claimed+=1 end
        end
    end
    ui.text("Global eligible "..total.." / reserved "..claimed)
    ui.text("Offline map / "..d.name.." / "..table.concat(center,", ").." / cap "..p.max)
    if self.preview then
        ui.text("Preview slots "..self.preview.ledger.count.." / "..self.preview.ledger.limit)
        if ui.button("End preview") then Workshop.cancel(self) end
    elseif ui.button("Preview anchors") then
        local ledger=Placement.new(p.max)
        local members={}
        local model=Factions.find(self.view,d.factionId).models[1].model
        for i=1,p.target do table.insert(members,{id="preview_"..i,model=model,preview=true}) end
        local session=table.freeze({})
        local tickets=ledger:allocate({{def=def,watch={ready=true},members=members,sessionId=session}},math.min(8,p.max))
        self.preview={ledger=ledger,tickets=tickets,session=session,deadline=self.ticks+300}
    end
end

local function inspector(self,ui)
    local s=self.view
    if self.replay then
        local r=self.replay
        local d=r.state.pendingDecisions[r.id]
        ui.text("Saved selection state "..d.selection.state)
        if ui.button("Replay latest choice") then
            local _,trace=D.evaluate(r.state,r.id,d)
            self.replay.result=trace.choice==r.trace.choice and trace.draw==r.trace.draw and trace.score==r.trace.score
        end
        if r.result~=nil then ui.text(if r.result then "Replay matched" else "Replay differs") end
    end
    ui.text("World "..s.worldId.." / "..s.clock.worldTimeMs.." ms / revision "..s.worldRevision)
    ui.text("Queued commands "..#self.queue.." / physical placement disabled")
    local slots=self.slots
    if slots then
        ui.text(slots.status..(if slots:isDirty() then " / dirty" else " / saved"))
        if slots.metrics then
            ui.text("Bank "..slots.metrics.nodes.." / 1024 nodes, "..slots.metrics.bytes.." bytes")
        end
    end
    for k,c in pairs(self.host.capabilities) do if not c.available then ui.text(k.." / "..c.reason) end end
    if self.issue or self.lastFailure then ui.text("Last error "..(self.issue or self.lastFailure)) end
    for id,c in pairs(s.conflictCursors) do
        ui.text(id.." / "..c.mode.." / "..c.phase.." / cursor "..c.cursor.." / profile "..c.profile.revision)
        ui.text("Participants "..table.concat(c.factions,", ").." / "..#c.members.." members")
        ui.text("Recovery "..(c.reason or c.mode).." / progress "..c.elapsedMs.." ms")
    end
    for id,r in pairs(s.receipts) do
        ui.text(id.." / "..r.status.." / "..(r.reason or r.instanceId or "waiting"))
    end
    for id,e in pairs(s.eventClaims.instances) do
        ui.text(id.." / "..e.state.." / "..(e.graph.steps[e.index] or "end").." / parent "..(e.parent or "none"))
        ui.text("Seats "..#e.seats.." / "..(e.reason or tostring(e.elapsedMs).." ms"))
    end
    for key in pairs(s.eventClaims.physical) do ui.text("Unconfirmed "..key) end
    for id,d in pairs(s.pendingDecisions) do
        ui.text(id.." / next "..d.due.." ms / max queue age "..d.maxAgeMs.." ms")
        if d.history then ui.text("Last result "..d.history.status.." at "..d.history.at) end
        if d.trace then
            ui.text("Choice "..d.trace.choice.." / draw "..tostring(d.trace.draw))
            local ranked=table.clone(d.trace.options)
            table.sort(ranked,function(a,b) return (a.score or -1)>(b.score or -1) end)
            for _,opt in ipairs(ranked) do ui.text(opt.key.." / "..(opt.reason or tostring(opt.score))) end
        end
    end
    for id,row in pairs(s.records) do
        if row.kind=="resident" then
            local applied=self.appearance.applied[id]
            ui.text(id.." / desired "..row.data.lookId.." / applied "..(if applied then applied.status else "unknown"))
            ui.text("Health "..row.data.health.status.." / "..(row.data.claim or "free"))
            if row.data.memberTypeId then
                local visual=s.records["visual_"..row.data.npcPresetId]
                local ai=s.records["ai_"..row.data.aiTypeId]
                if visual and ai then
                    ui.text("Refresh "..id.." / look "..row.data.lookId.." to "..visual.data.lookId
                        .." / AI revision "..row.data.aiRevision.." to "..ai.revision)
                    if ui.button("Refresh pinned presets "..id) then
                        self:enqueue(Members.command(s,"refresh-member",row.data.homeTerritoryId,{members={id}}))
                    end
                end
            end
        end
    end
end

local function automation(self,ui)
    local s=self.view
    self.policy=self.policy or copy(Samples.policy)
    local p=self.policy
    local c=p.commitment
    toggle(ui,"Weighted variation",p.variation,"enabled")
    slider(ui,"Minimum score",p.selection,"minimumScore",0,1)
    slider(ui,"Switch margin",c,"switchMargin",0,1)
    slider(ui,"Hold seconds",c,"minimumSeconds",1,120,true)
    slider(ui,"Cooldown seconds",c,"cooldownSeconds",1,120,true)
    for _,f in ipairs(p.decisionTypes[1].considerations) do
        slider(ui,"Weight "..f.input,f,"weight",0,10)
        if ui.button(f.input.." curve "..f.curve) then
            f.curve=if f.curve=="linear" then "smooth" elseif f.curve=="smooth" then "threshold" else "linear"
            f.threshold=if f.curve=="threshold" then .5 else nil
        end
    end
    self.conflict=self.conflict or copy(Samples.conflict)
    local war=self.conflict
    toggle(ui,"Conflict enabled",war,"enabled")
    slider(ui,"Concurrent conflicts",war,"maxConcurrentPerTerritory",1,4,true)
    toggle(ui,"Ownership eligible",war,"allowOwnershipChange")
    toggle(ui,"Offscreen",war,"offscreenEnabled")
    slider(ui,"Interval seconds",war,"offscreenIntervalSeconds",1,60,true)
    slider(ui,"Minimum duration s",war.durationSeconds,1,1,600,true)
    slider(ui,"Maximum duration s",war.durationSeconds,2,1,900,true)
    for area,id in pairs(s.owners) do
        local d=s.pendingDecisions[id]
        if ui.button("Assign routine "..area) then
            self:enqueue(D.command(s,id,"configure",{policy=p,catalog={routine_activity=Samples.event}}))
        end
        if d and ui.button("Schedule 80% "..area) then
            self:enqueue(D.command(s,id,"observe",{observations={scheduleFit={
                value=.8,confidence=1,source="editor",at=s.clock.worldTimeMs,expires=s.clock.worldTimeMs+60000}}}))
        end
        if ui.button("Test conflict "..area) then
            local rival=if id=="tideworks" then "ember_lane" else "tideworks"
            self:enqueue(Conflicts.command(s,"war_"..s.worldRevision,"start",{area=area,
                profile=war,factions={id,rival},members={}}))
        end
        for _,spot in ipairs(s.records[area].data.activitySpots) do
            local args={factionId=id,territoryId=area,spotId=spot.id}
            local graph,why=Graph.build(Samples.event,args,{},"offscreen")
            if graph then ui.text(table.concat(graph.steps," > ")) else ui.text(why) end
            for i=1,spot.capacity do
                local seat=area.."/"..spot.id.."/"..i
                ui.text(seat.." / "..(s.eventClaims.seats[seat] or "free"))
            end
            if ui.button("Request "..area.."/"..spot.id) then
                local r=Events.request(s,Samples.event,args)
                self:enqueue(Events.command(s,"submit",r.requestId,{request=r,definition=Samples.event}))
            end
        end
    end
end

function Workshop.menu(self,ui)
    if not self.host.api.isPlaying then
        ui.text("Offline clock / automatic gameplay timing unavailable")
        if ui.button("Step offline 5 seconds") then self.step=5 end
    end
    for _,tab in ipairs({"Presets","Automation","Inspector"}) do
        if ui.button(tab) then self.tab=tab end
    end
    if self.tab=="Inspector" then inspector(self,ui) return end
    if self.tab=="Automation" then automation(self,ui) return end
    local s=self.view
    ui.text("Harbor examples / Offline only")
    if ui.button("New faction") then
        local n=1
        while s.records["custom_"..n] or s.retired["custom_"..n] do n+=1 end
        local d=copy(Samples.faction)
        d.id,d.name="custom_"..n,"New faction"
        self:editFaction(d.id,d)
        return
    end
    if not s.records[Samples.faction.id] and ui.button("Duplicate Harbor Crew") then
        self:editFaction(Samples.faction.id,Samples.faction)
    elseif s.records[Samples.faction.id] and not s.records[Samples.area.id] and ui.button("Duplicate Harbor Courtyard") then
        self:editTerritory(Samples.area.id,Samples.area)
    elseif s.records[Samples.area.id] and not s.records[Samples.area.id].data.population.composition
        and ui.button("Link Harbor member types") then
        local patch=copy(Samples.patch)
        patch.factionPatch.expectedRevision=s.records[Samples.faction.id].revision
        patch.territoryPatch.expectedRevision=s.records[Samples.area.id].revision
        self:enqueue(Members.command(s,"member-patch",Samples.area.id,{patch=patch}))
    end
    for id,row in pairs(s.records) do
        if row.kind=="faction" then
            ui.text("Custom / "..row.data.name)
            references(ui,s,id)
            if ui.button("Copy faction "..id) then self:enqueue(Factions.command(s,"duplicate",id)) end
            if ui.button("Delete unused "..id) then self:enqueue(Factions.command(s,"delete",id)) end
        elseif row.kind=="visual" or row.kind=="ai" then
            local d=row.data
            ui.text(d.name.." / revision "..row.revision.." / override ms "..tostring(d.durationMs or 0))
            for key,def in pairs(s.records) do
                for _,t in ipairs(def.data.memberTypes or {}) do
                    if (row.kind=="visual" and t.npcPresetId==d.id) or (row.kind=="ai" and t.aiTypeId==d.id) then
                        ui.text("Affects "..key.." / "..t.name)
                        references(ui,s,key)
                    end
                end
            end
            if ui.button("Edit profile "..id) then
                self.draft,self.originalDraft=copy(d),d
                self.base=Members.command(s,"profile-save",nil,{kind=row.kind})
            end
        end
    end
end

function Workshop.profile(self,ui)
    local d=self.draft
    ui.text(d.name.." / "..self.base.kind.." / changes affect future members until refresh")
    name(self,ui,d,self.base.kind)
    if self.base.kind=="visual" then
        ui.text("Required "..table.concat(d.requiredFeatures,", ").." / variants "..table.concat(d.variationIds,", "))
        for _,row in pairs(self.view.records) do
            if row.kind~="faction" then continue end
            for _,m in ipairs(row.data.models) do
                if m.model~=d.model then continue end
                for _,look in ipairs(m.looks) do
                    if look.verification~="unavailable" and ui.button("Select "..row.id.."/"..look.id) then d.lookId=look.id end
                end
            end
        end
    else
        ui.text(d.behaviorProfileId.." / accuracy unavailable / override ms "..(d.durationMs or 0))
        ui.text("Health "..tostring(d.maxHealth or "inherited").." / live readback unverified")
    end
    if ui.button("Save profile") then self:saveDraft()
    elseif ui.button("Cancel profile") then self.draft=nil end
end
return Workshop
