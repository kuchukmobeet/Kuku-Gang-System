-- The VISE watcher and exports are real. All game operations go to tracked_fake.
-- The harness prepends a scenario name and changes both client files between ticks.
local Keeper=require("keeper")
local member={id="local_1",status="eligible",homeTerritoryId="dock",factionId="crew",model="a_m_y_skater_01"}
local state={sessionId=table.freeze({}),owners={dock="crew"},records={
    local_1={kind="resident",bindingGeneration=1,data=member},
}}
local world={state=state}
local n,t=require("tracked_fake")(world,{},"0x4BEC7AD8E68C98D3",string.rep("p",16),string.rep("b",16))
local keeper=Keeper.new(t,vise.exports,"kuku.test.")
local subject=string.rep("a",16)
local site={id="dock",population={max=1,target=1},
    boundary={type="circle",center={0,0,0},radius=8,minZ=-1,maxZ=1},
    spawnAnchors={{id="dock1",position={1,2,0},capacity=1,headingRadians=0,weight=1}}}
local request={def=site,members={member},sessionId=state.sessionId,watch={ready=true}}
local announced,done=false,false
vise.on_tick(function()
    if done then return end
    n.frame+=1
    if n.frame<3 then return end
    if keeper.phase=="idle" then
        local tickets=t.ledger:allocate({request},1,nil,function(ticket) return keeper:submit(ticket) end)
        assert(#tickets==1 and n.count==1)
        if scenario=="reload" then n.results[1]={2,subject} end
    end
    if n.deleted then n.absent=n.deleted end
    local phase,status=keeper:tick()
    if phase=="watching" and not announced then
        assert(status==(if scenario=="reload" then "active" else "pending"))
        vise.log("KEEPER armed "..status)
        announced=true
    elseif phase=="draining" and not n.results[1] then
        -- Only make the simulated NPC available after loss is detected.
        assert(n.releases==0 and n.deletes==0)
        n.results[1]={2,subject}
    elseif phase=="finished" then
        assert(n.count==1 and n.releases==1 and n.deletes==1 and n.deleted==subject)
        assert(t.ledger.count==0 and t.guard.writes==0)
        for _,map in ipairs({t.byId,t.byTicket,t.ledger.bindings,t.guard.requests,t.guard.handles,t.guard.identities}) do
            assert(next(map)==nil)
        end
        assert(keeper:submit(keeper.ticket)==false)
        vise.log("KEEPER drained "..keeper.loss)
        done=true
    end
end)
