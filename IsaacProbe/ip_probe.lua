-- Read-only Isaac diagnostic module. No input, RNG, damage or entity changes.
-- One logical update is one observation. Never keep entity userdata across ticks.
local M = {}
local function emit(...)
    local parts = {"IP1"}
    for i=1,select("#", ...) do
        local value = select(i, ...)
        parts[#parts + 1] = (tostring(value):gsub("[|\r\n]", " "))
    end
    Isaac.DebugString(table.concat(parts,"|"))
end

local function eid(e)
    return e.Type .. "." .. e.Variant .. "." .. e.SubType
end
local function key(e)
    return GetPtrHash(e) .. "/" .. e.InitSeed
end
local function owner(e)
    local src=e.SpawnerEntity
    if not src or not src:Exists() then src=e.Parent end
    if src and src:Exists() then return src end
end
local function xy(v)
    return v and ("%.2f,%.2f"):format(v.X,v.Y) or "-"
end

-- Call from an existing bot ONLY when its decision changes. A selection is
-- not confirmation of a purchase. The last field can contain score details.
function M.decision(pickup, action, reason)
    emit("DECISION", Game():GetFrameCount(), key(pickup), pickup.SubType,
        action, reason or "")
end

-- Squared distance to a finite segment, including degenerate segments.
function M.segmentDist2(p, a, b)
    local x,y = b.X-a.X, b.Y-a.Y
    local u,v = p.X-a.X, p.Y-a.Y
    local d = x*x+y*y
    local t = d > 0 and math.min(1,math.max(0,(x*u+y*v)/d)) or 0
    u,v = u-t*x,v-t*y
    return u*u+v*v
end

-- Geometry check for a current, open laser polyline, NOT a damage predicate.
-- nil means unsupported/unknown; it is not evidence that the path is safe.
function M.laserDist2(laser, p)
    if laser:IsCircleLaser() then return nil end
    local samples = laser:GetSamples()
    if not samples or #samples < 2 then return nil end
    local a, best = samples:Get(0), math.huge
    if not a then return nil end
    for i=1,#samples-1 do
        local b = samples:Get(i)
        if not b then return nil end
        best = math.min(best, M.segmentDist2(p,a,b))
        a = b
    end
    return best
end

local function finish(ep, ending)
    emit("EP",ep.kind,ep.file,ep.anim,ep.state,ep.firstFrame,ep.n,
        ep.laser,ep.projectile,ep.start,ending)
end

function M.attach(mod, options)
    local config = options or {}
    local episodes, shots, items = {}, {}, {}
    local missed = {laser=0, projectile=0}
    local function flush()
        for _,ep in pairs(episodes) do finish(ep,"room") end
        for kind,n in pairs(missed) do
            if n > 0 then emit("UNLINKED",kind,n) end
            missed[kind] = 0
        end
        for k,v in pairs(items) do emit("ITEM","room",v.tick,k,v.id,v.wait,v.group,v.price) end
        episodes, shots, items = {}, {}, {}
    end
    local function observeNPC(npc, current, tick)
        local k, kind = key(npc), eid(npc)
        local sprite = npc:GetSprite()
        local file, anim, frame = sprite:GetFilename(),sprite:GetAnimation(),sprite:GetFrame()
        local ep, why = episodes[k], "first"
        local previous=ep
        if ep then
            if ep.kind ~= kind or ep.file ~= file or ep.anim ~= anim then
                why = "change"
            elseif frame < ep.frame then
                why = "loop"
            end
            if why ~= "first" then
                finish(ep,why)
                ep = nil
            end
        end
        if not ep then
            ep = {kind=kind,file=file,anim=anim,state=npc.State,firstFrame=frame,
                start=why,laser=-1,projectile=-1,n=0}
        end
        if config.timeline then
            local collision=npc.EntityCollisionClass
            local marked=npc.TargetPosition and npc.TargetPosition.X>0 and npc.TargetPosition.Y>0 or false
            if not previous or why=="change" or previous.collision~=collision or previous.lastState~=npc.State
                or (anim=="JumpDown" and marked~=previous.marked) then
                local src=owner(npc)
                emit("NPC",tick,k,kind,anim,frame,npc.State,collision,xy(npc.Position),
                    xy(npc.Velocity),xy(npc.V1),xy(npc.TargetPosition),src and key(src) or "-")
            end
            if previous and previous.kind==kind and previous.hp and npc.HitPoints<previous.hp then
                emit("HP",tick,k,kind,previous.hp,npc.HitPoints)
            end
            ep.collision,ep.lastState,ep.hp=collision,npc.State,npc.HitPoints
            ep.marked=marked
        end
        ep.frame, ep.n = frame, ep.n+1
        current[k] = ep
    end

    local function observeItem(p,tick,current)
        if not p or p.SubType <= 0 then return end
        local k = key(p)
        local old = items[k]
        local v = {id=p.SubType, wait=p.Wait, group=p.OptionsPickupIndex,
            price=p.Price, tick=tick}
        current[k] = v
        local event
        if not old then event = "seen"
        elseif v.id ~= old.id then event = "changed"
        elseif old.wait > 0 and v.wait <= 0 then event = "wait_over"
        elseif old.wait <= 0 and v.wait > 0 then event = "waiting"
        elseif v.group ~= old.group or v.price ~= old.price then event = "terms" end
        if event then emit("ITEM",event,tick,k,v.id,v.wait,v.group,v.price) end
    end

    local function update()
        local tick, entities = Game():GetFrameCount(), Isaac.GetRoomEntities()
        local active, present, available = {}, {}, {}
        for _,e in ipairs(entities) do
            if e.Type == EntityType.ENTITY_PICKUP then
                if config.pickups ~= false and e.Variant == PickupVariant.PICKUP_COLLECTIBLE then
                    observeItem(e:ToPickup(),tick,available)
                end
            elseif not config.onlyType or e.Type == config.onlyType then
                local npc = e:ToNPC()
                if npc then observeNPC(npc,active,tick) end
            end
        end
        for k,ep in pairs(episodes) do
            if not active[k] then finish(ep,"lost") end
        end
        for k,v in pairs(items) do
            if not available[k] then emit("ITEM","gone",tick,k,v.id,v.wait,v.group,v.price) end
        end
        -- Resolve only direct, live NPC references. Never infer ownership
        -- from proximity or type alone in rooms with multiple enemies.
        for _,e in ipairs(entities) do
            local kind
            if e.Type == EntityType.ENTITY_LASER then kind = "laser"
            elseif e.Type == EntityType.ENTITY_PROJECTILE then kind = "projectile" end
            if kind then
                local k = key(e)
                present[k] = true
                if not shots[k] then
                    local src=owner(e)
                    if src then
                        local ep = active[key(src)]
                        if ep then
                            if ep[kind] < 0 then
                                ep[kind] = ep.n-1
                                emit("SHOT",tick,ep.kind,ep.anim,ep.frame,kind,ep[kind],key(src))
                            end
                        elseif src.Type ~= EntityType.ENTITY_PLAYER and
                               src.Type ~= EntityType.ENTITY_FAMILIAR and
                               (not config.onlyType or config.onlyType == src.Type) then
                            missed[kind] = missed[kind]+1
                        end
                    else
                        missed[kind] = missed[kind]+1
                    end
                end
            end
        end
        episodes, shots, items = active, present, available
    end
    mod:AddCallback(ModCallbacks.MC_POST_NEW_ROOM,flush)
    mod:AddCallback(ModCallbacks.MC_POST_GAME_END,flush)
    mod:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT,flush)
    mod:AddCallback(ModCallbacks.MC_POST_UPDATE,update)
    if config.timeline then
        -- A summon can be gone by the first room snapshot. Only sample
        -- initialization fields here. The first NPC observation adds state.
        mod:AddCallback(ModCallbacks.MC_POST_NPC_INIT,function(_,e)
            if config.onlyType and config.onlyType~=e.Type then return end
            local src=e.SpawnerEntity
            emit("SPAWN",Game():GetFrameCount(),key(e),eid(e),xy(e.Position),xy(e.Velocity),
                src and src:Exists() and key(src) or "-",e.SpawnerType,e.SpawnerVariant)
        end)
        mod:AddCallback(ModCallbacks.MC_POST_FIRE_TEAR,function(_,e)
            local src=owner(e)
            emit("TEAR",Game():GetFrameCount(),key(e),xy(e.Position),xy(e.Velocity),
                src and key(src) or "-",src and eid(src) or "-")
        end)
    end
    if config.damageMarkers ~= false then
        mod:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG,
            function(_,player,amount,flags,ref,_,extra)
                -- Damage requested; subsequent logic may cancel it.
                local function source(r)
                    local e = r and r.Entity
                    return e and e:Exists() and eid(e) or "?"
                end
                local entity=ref and ref.Entity
                emit("DAMAGE_REQUEST",Game():GetFrameCount(),key(player),amount,flags,
                    source(ref),source(extra),entity and entity:Exists() and key(entity) or "-")
                -- Deliberately return nothing.
            end, EntityType.ENTITY_PLAYER)
    end
end
return M
