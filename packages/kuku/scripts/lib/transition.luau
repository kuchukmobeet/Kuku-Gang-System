-- Runtime only. A trusted provider must identify physical worlds independently
-- of both the player and the save counter. No provider is installed by default.
local Records = require("@/records")
local Transition = {}
local issuing = {}

-- One-shot authorization, private to the synchronous finalization below.
function Transition.consume(target, proof)
    if not proof or issuing[target] ~= proof then return false end
    issuing[target] = nil
    return true
end

local function confirm(target, session)
    local proof = table.freeze({})
    issuing[target] = proof
    local ok, accepted = pcall(target.confirmTeardown, target, session, proof)
    local used = issuing[target] == nil
    issuing[target] = nil
    return ok and accepted == true and used
end

local function read(fn)
    local ok, result = pcall(fn)
    if not ok or type(result) ~= "table" or getmetatable(result) then return nil end
    return table.clone(result)
end

local function ready(s)
    return s and s.ready == true and s.loading == false and s.fresh == true
        and type(s.process) == "table" and type(s.instance) == "table"
        and type(s.story) == "string" and #s.story > 0
        and Records.integer(s.generation) and Records.integer(s.frame)
end

local function matches(a, b)
    return ready(b) and a.process == b.process and a.instance == b.instance
        and a.story == b.story and a.generation == b.generation and b.frame >= a.frame
end

-- The provider's retirement callback must attest both the destruction of the
-- old entity world AND disposal of pending host creation tasks. A save read
-- can warn of a transition but cannot substitute for either observation.
function Transition.bind(slots, tracker, provider, stage, install)
    local old = slots.world
    if slots.transition or slots.suspended or not old or old.physicalBlocked
        or type(tracker) ~= "table" or tracker.world ~= old or tracker.boundary
        or type(tracker.current) ~= "function" or not tracker:current()
        or type(provider) ~= "table" or type(provider.retirement) ~= "function" then
        return nil, "unavailable"
    end
    local origin = read(provider.sample)
    if not ready(origin) then return nil, "unverified-origin" end
    local session = old.state.sessionId
    local phase, previous, lockedState, candidate = "watching", nil, nil, nil
    local control = {}
    local busy, failure = false, nil

    local function associated()
        return slots.transition == control and slots.world == old and old.state.sessionId == session
    end
    local function stop(reason)
        phase, failure = "blocked", reason
        return false, reason
    end
    function control:continuous()
        if phase ~= "watching" then return false end
        local sample = read(provider.sample)
        if associated() and not slots.suspended and not old.suspended and matches(origin, sample) then
            origin.frame = sample.frame
            return true
        end
        phase = "waiting"
        lockedState = old.state
        if associated() then slots:suspend() else phase = "blocked" end
        return false
    end

    local function recover()
        if phase == "complete" or phase == "blocked" then return false, failure or phase end
        if phase == "watching" then
            if control:continuous() then return false, "watching" end
            tracker:current()
            return false, "suspended"
        end
        if not associated() or not slots.suspended or old.state ~= lockedState
            or not old.suspended or slots:isDirty() or not slots.bank then
            return stop("checkpoint-unavailable")
        end
        if tracker:current() or tracker.discarded then return stop("transport-changed") end
        local sample = read(provider.sample)
        if not ready(sample) or sample.instance == origin.instance then
            if previous then return stop("world-changed-again") end
            previous = nil
            return false, "waiting-for-world"
        end
        if sample.process ~= origin.process or sample.story ~= origin.story
            or sample.generation < origin.generation then return stop("wrong-association") end
        if not previous then previous = sample return false, "settling" end
        if not matches(previous, sample) then return stop("world-changed-again") end
        if sample.frame == previous.frame then return false, "settling" end
        previous = sample
        local event = read(provider.retirement)
        if not event or event.process ~= origin.process or event.retired ~= origin.instance
            or event.successor ~= sample.instance or event.entitiesGone ~= true
            or event.requestsGone ~= true then return false, "waiting-for-teardown" end

        -- Decode into a detached candidate. Storage may call back or fail.
        if not candidate then
            candidate = stage()
            if not candidate or candidate.world.state.sessionId == session then return stop("checkpoint-changed") end
            if candidate.prepare then return false, "preparing" end
        elseif candidate.prepare then
            local done = candidate.prepare()
            if done == nil then return stop("cannot-reconcile") end
            if not done then return false, "preparing" end
        end
        local final = read(provider.sample)
        if not matches(sample, final) or not associated() or not slots.suspended
            or old.state ~= lockedState or slots:isDirty() then return stop("interrupted") end
        -- From here to publication there are no storage reads or game calls.
        if not confirm(tracker, session) or tracker.ledger.count ~= 0
            or not confirm(candidate.world, candidate.world.state.sessionId) then
            return stop("retirement-failed")
        end
        phase = "complete"
        slots.transition = nil
        install(candidate)
        return true, "recovered"
    end
    function control:step()
        if busy then return false, "busy" end
        busy = true
        local ok, success, reason = pcall(recover)
        busy = false
        if not ok then return stop("provider-error") end
        return success, reason
    end
    slots.transition, tracker.boundary = control, control
    return control
end

return table.freeze(Transition)
