-- Training only. All speed changes are local to this mod and this run.
local mod = RegisterMod("Isaac Training", 1)
local cfg = include("training_config")
local game = Game()
local C = ModCallbacks
local half = EntityFlag.FLAG_INTERPOLATION_UPDATE
local clock = {running=false, rate=1, generation=0, inside=false}
local selected, toggleDown, cycleDown = cfg.speed, false, false
local started, frames, measured, blocks, cuts = nil, 0, nil, 0, 0
local since, total, extra, blocked
local gridCuts, speedCuts, holds

local function log(text)
    Isaac.DebugString("[Training] "..text)
end

local function resetMeter()
    started, frames, measured, blocks, cuts = nil, 0, nil, 0, 0
    gridCuts, speedCuts, holds, clock.reason = 0, 0, 0, nil
end

-- Keep the nested callbacks visible to other mods. Only this scheduler
-- must ignore its own re-entry. Any change of context cancels the batch.
function clock:setRate(rate)
    assert(type(rate)=="number" and rate%1==0 and rate>=1 and rate<=60, "Invalid training speed")
    self.generation = self.generation + 1
    self.rate = rate
    resetMeter()
    log(("rate=%d tick=%d"):format(rate,game:GetFrameCount()))
end

local function finish()
    if clock.running and cfg.logStats and since then
        local elapsed=Isaac.GetTime()-since
        log(("total frames=%d ms=%d x=%.3f extra=%d grid=%d"):format(
            total,elapsed,total*1000/(30*math.max(1,elapsed)),extra,blocked))
    end
    clock.running = false
    clock.rate = 1
    clock.generation = clock.generation + 1
    resetMeter()
end

local function boundary()
    clock.generation = clock.generation + 1
end

mod:AddCallback(C.MC_POST_GAME_STARTED,function(_,continued)
    finish()
    clock.running = true
    since,total,extra,blocked = Isaac.GetTime(),0,0,0
    toggleDown, cycleDown = false, false
    selected = cfg.speed
    if cfg.startEnabled and not continued and game:GetNumPlayers()==1 then
        clock:setRate(selected)
    end
    log(("begin speed=%d continued=%s"):format(clock.rate,tostring(continued)))
end)
mod:AddCallback(C.MC_PRE_GAME_EXIT,finish)
mod:AddCallback(C.MC_POST_GAME_END,finish)
mod:AddCallback(C.MC_POST_NEW_ROOM,boundary)
mod:AddCallback(C.MC_POST_NEW_LEVEL,boundary)

local function meter()
    local now = Isaac.GetTime()
    if not started or now<started then
        started,frames,blocks,cuts = now,0,0,0
        return
    end
    frames = frames+1
    if now-started>=2000 then
        measured = frames*1000/(30*(now-started))
        if cfg.logStats then
            log(("stats set=%d tick=%d frames=%d ms=%d x=%.3f batches=%d cuts=%d grid=%d fast=%d hold=%d"):format(
                clock.rate,game:GetFrameCount(),frames,now-started,measured,blocks,cuts,gridCuts,speedCuts,holds))
        end
        started,frames,blocks,cuts = now,0,0,0
        gridCuts,speedCuts,holds = 0,0,0
    end
end

local function playerStep(p)
    p:Update()
end

-- Check the whole swept footprint, including the starting side. Extend
-- only its leading edges, by at most two units. A stationary player or
-- one sliding parallel to a wall no longer pays for unused side padding.
local min,max,ceil=math.min,math.max,math.ceil
local function solid(room,x,y,flying)
    local point=Vector(x,y)
    local c=room:GetGridCollisionAtPos(point)
    if c==0 then return false end
    if not flying then return true end
    if c==GridCollisionClass.COLLISION_PIT then return false end
    if c==GridCollisionClass.COLLISION_OBJECT or c==GridCollisionClass.COLLISION_SOLID then
        local tile=room:GetGridEntity(room:GetGridIndex(point))
        if tile and tile:GetType()==GridEntityType.GRID_ROCK then return false end
    end
    return true
end

local function nearGrid(p, room)
    local pos,v = p.Position,p.Velocity
    if v:LengthSquared()>18*18 then return "fast" end
    local r,dx,dy=p.Size,v.X,v.Y
    local px,py=pos.X,pos.Y
    local x,y=px+dx,py+dy
    if not room:IsPositionInRoom(Vector(x,y),r) then return "grid" end
    x,y=x+max(-2,min(2,dx)),y+max(-2,min(2,dy))
    local left,right=min(px,x)-r,max(px,x)+r
    local top,bottom=min(py,y)-r,max(py,y)+r
    local flying=p.CanFly and p.GridCollisionClass==EntityGridCollisionClass.GRIDCOLL_WALLS
    -- A tile is 40 units wide. Larger players may span a third column
    -- or row. Do not let an obstacle disappear between corner samples.
    local nx,ny=max(1,ceil((right-left)/40)),max(1,ceil((bottom-top)/40))
    for j=0,ny do
        local row=top+(bottom-top)*j/ny
        for i=0,nx do
            if solid(room,left+(right-left)*i/nx,row,flying) then return "grid" end
        end
    end
end

local function advance()
    local batch, generation = Isaac.GetTime(), clock.generation
    blocks = blocks+1
    clock.reason=nil
    for i=2,clock.rate do
        if clock.generation~=generation or game:IsPaused() or game:GetNumPlayers()~=1 then break end
        local p = Isaac.GetPlayer(0)
        if not p or p:IsDead() or p:IsHoldingItem() or not p:AreControlsEnabled() then
            holds,clock.reason=holds+1,"hold"
            break
        end
        if p:HasEntityFlags(half) then error("unexpected interpolation phase") end
        local reason=nearGrid(p,game:GetRoom())
        if reason then
            clock.reason=reason
            blocked=blocked+1
            if reason=="fast" then speedCuts=speedCuts+1 else gridCuts=gridCuts+1 end
            break
        end
        if Isaac.GetTime()-batch>=cfg.batchMs then cuts,clock.reason=cuts+1,"budget" break end
        local t = game:GetFrameCount()
        -- Between two 30 Hz updates Isaac performs one player half-step.
        -- An unmarked player update would also advance firing and effects.
        p:AddEntityFlags(half)
        local ok,err = pcall(playerStep,p)
        if p:Exists() then p:ClearEntityFlags(half) end
        if not ok then error(err) end
        if clock.generation~=generation or game:IsPaused() or not p:Exists() or p:IsDead() then break end
        game:Update()
        if clock.generation~=generation or game:IsPaused() then break end
        if game:GetFrameCount()~=t+1 then error("unexpected game frame delta") end
    end
end

mod:AddPriorityCallback(C.MC_POST_UPDATE,CallbackPriority.LATE+100,function()
    if not clock.running then return end
    total=total+1
    if clock.inside then extra=extra+1 end
    if cfg.showHud or cfg.logStats then meter() end
    if clock.inside or clock.rate==1 then return end
    clock.inside=true
    local ok,err=pcall(advance)
    clock.inside=false
    if not ok then
        clock:setRate(1)
        log("error "..tostring(err))
    end
end)

mod:AddCallback(C.MC_POST_RENDER,function()
    if not clock.running then return end
    local toggle=Input.IsButtonPressed(cfg.toggle,0)
    local cycle=Input.IsButtonPressed(cfg.cycle,0)
    if game:IsPaused() then
        resetMeter()
    elseif game:GetNumPlayers()==1 then
        if toggle and not toggleDown then
            clock:setRate(clock.rate>1 and 1 or selected)
        elseif cycle and not cycleDown then
            local nextRate=cfg.steps[1]
            for _,v in ipairs(cfg.steps) do if v>selected then nextRate=v break end end
            selected=nextRate
            if clock.rate>1 then clock:setRate(selected) end
        end
        if cfg.showHud then
            local actual=measured and ("%.1fx"):format(measured) or "..."
            local status=clock.rate>1 and "ON" or "OFF"
            Isaac.RenderText(("Train %s  F9  F10 %dx  real %s%s"):format(status,selected,actual,
                clock.reason and ("  "..clock.reason) or ""),
                6,Isaac.GetScreenHeight()-16,0.55,1,0.85,1)
        end
    end
    toggleDown,cycleDown=toggle,cycle
end)
