local Ownership=require("@/ownership")
local function guarded()
    local req=request(site(),3)
    req.sessionId=table.freeze({})
    local ledger=Placement.new(3)
    local guard=Ownership.new(ledger,req.sessionId)
    local tickets=ledger:allocate({req},3)
    local a=assert(guard:begin(tickets[1],"model",1))
    local b=assert(guard:begin(tickets[2],"model",1))
    local proof={member=a.ticket.memberId,token=a,exists=true,isPlayer=false,player="p",handle="h",
        model="model",generation=1,identity="creation-a",session=req.sessionId,correlated=true}
    return guard,a,b,proof
end

test("ownership",function()
    local g,a,b,p=guarded()
    for key,value in pairs({token=b,member="ambient",model="other",generation=2,session={},exists=false,
        isPlayer=true,player="h",correlated=false}) do
        local bad=table.clone(p)
        bad[key]=value
        equal(key,false,g:arrive(a,bad))
    end
    p.player=nil
    equal("missing-player",false,g:arrive(a,p))
    p.player="p"
    equal("confirmed",true,g:arrive(a,p))
    equal("duplicate",false,g:arrive(a,p))
    local other=table.clone(p)
    other.token,other.member=b,b.ticket.memberId
    equal("unique",false,g:arrive(b,other))
    local calls=0
    local function apply() calls+=1 end
    p.identity="reused"
    equal("reuse",false,g:write(a,p,apply))
    p.identity="creation-a"
    p.exists=false
    equal("missing",false,g:write(a,p,apply))
    p.exists=true
    equal("zero-writes",0,calls)
    equal("allowed",true,g:write(a,p,apply))
    equal("once",1,calls)
    equal("retired",true,g:stop(a,"retired"))
    equal("late",false,g:write(a,p,apply))
    equal("released",nil,next(g.handles))
end)

test("quarantine",function()
    local g,a,b,p=guarded()
    local n=g.ledger.count
    equal("reserved",true,n>=2)
    equal("not-issued",true,g:stop(b,"unqueued"))
    equal("timeout",false,g:stop(a,"timeout"))
    equal("held",n-1,g.ledger.count)
    equal("late-arrival",false,g:arrive(a,p))
    equal("teardown",true,g:stop(a,"teardown"))
    equal("no-repeat",false,g:stop(a,"teardown"))
    equal("restored",n-2,g.ledger.count)
    equal("no-writes",0,g.writes)
    equal("no-requests",nil,next(g.requests))
    equal("disabled",false,Host.new({}).capabilities.spawning.available)
end)
