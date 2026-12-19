-- The packaged kit includes its own clock and AI. See docs/arena.md.
local mod=RegisterMod("Isaac Arena",1)
local cfg=include("arena_settings")
local rules=include("arena_logic")
local driver=include("arena_pilot")
local clock=include("arena_clock")
local game=Game()
local C=ModCallbacks
local state,active,automatic="idle",false,cfg.autoStart
local plan,stats,round,session,entered,born,deadline
local retries,rejected=0,0
local message,available="",false
local function log(fmt,...)
    Isaac.DebugString("[Arena] "..fmt:format(...))
end
local function hp(p) return p:GetHearts()+p:GetSoulHearts() end
local function layout()
    local data=game:GetLevel():GetCurrentRoomDesc().Data
    return data and ("%d.%d"):format(data.Type,data.Variant) or "-"
end
local function validPlayer()
    return game:GetNumPlayers()==1 and Isaac.GetPlayer(0):GetPlayerType()==PlayerType.PLAYER_ISAAC
        and not game:IsGreedMode() and game.Challenge==0
end
local function stop(kind,reason)
    active,round,state=false,nil,kind
    driver.hold()
    clock:setRate(1)
    message=reason or ""
    local text=stats and rules.summary(stats) or "n=0"
    log("%s %s wall=%d rejected=%d reason=%s",kind,text,Isaac.GetTime()-(session or 0),
        rejected,(message:gsub("%s+","_")))
end
local function safe(fn,...)
    local ok,err=pcall(fn,...)
    if not ok then stop("error",tostring(err)) end
end

local function start()
    if active or not available or not validPlayer() then return end
    stats,session,message=rules.totals(),Isaac.GetTime(),""
    retries,rejected=0,0
    plan=rules.validate(cfg)
    local known={}
    for _,id in pairs(EntityType) do known[id]=true end
    for _,e in ipairs(plan.enemies) do assert(known[e[1]],"unknown NPC type "..e[1]) end
    active,state=true,"next"
    driver.hold()
    clock:setRate(1)
    log("begin v=2 stage=%s room=%s enemies=%s count=%d rounds=%d speed=%d limit=%d seed=%d fixed=%d ai=%s tracks=%d",
        cfg.stage,cfg.room,plan.label,#plan.enemies,cfg.rounds,cfg.speed,cfg.timeout*30,cfg.seed,cfg.fixed and 1 or 0,
        cfg.aiVersion or "-",cfg.trackNpcs and 1 or 0)
end

-- Optional in-game console. Only parse numeric game identifiers and settings.
-- No user-supplied command string is forwarded to ExecuteCommand.
mod:AddCallback(C.MC_EXECUTE_CMD,function(_,command,args)
    if command:lower()~="arena" then return end
    local text=(args or ""):lower():match("^%s*(.-)%s*$")
    if text=="stop" then
        if active then stop("abort","manual") end
        return "Arena stopped"
    end
    if active then return "Busy. F3 or arena stop" end
    if not available then return "Start a fresh solo Isaac run first" end
    if text=="start" then
        safe(start)
        return active and "Starting. This restarts the test run." or message
    end
    local ok,settings,parsed=pcall(rules.parse,text,cfg)
    if not ok then return tostring(settings) end
    cfg,plan,stats,state,message=settings,parsed,nil,"idle",""
    return "Ready: "..cfg.stage.." "..cfg.room.." "..plan.label..". F2 or arena start"
end)

local function opened(continued)
    available=not continued and validPlayer() and game:GetLevel():GetStage()==1
    if active then
        assert(state=="restart" and available,"unexpected restart or character")
        if stats.n==cfg.rounds then stop("end","complete") return end
        state,born="stage",game:GetFrameCount()
        deadline=Isaac.GetTime()+10000
    elseif automatic then
        automatic=false
        if available then start() else log("error ineligible_start") end
    else
        state="idle"
    end
end
mod:AddCallback(C.MC_POST_GAME_STARTED,function(_,cont) safe(opened,cont) end)
mod:AddCallback(C.MC_PRE_GAME_EXIT,function()
    available=false
    if active and state~="restart" then stop("abort","exit") end
end)
mod:AddCallback(C.MC_POST_NEW_ROOM,function()
    if not active then
        if game:GetFrameCount()>1 then available=false end
        return
    end
    if state=="enter" then
        entered=game:GetFrameCount()
    elseif state=="fight" then
        stop("abort","left_room")
    end
end)

local function choseStage()
    local l=game:GetLevel()
    return l:GetStage()==plan.stage and l:GetStageType()==plan.stageType
end
local function canStand(r,v)
    if not r:IsPositionInRoom(v,15) or r:GetGridCollisionAtPos(v)~=0 then return false end
    local tile=r:GetGridEntity(r:GetGridIndex(v))
    return not tile or tile:GetType()==GridEntityType.GRID_DECORATION
end
local function place(r)
    local center=r:GetCenterPos()
    local cells,origin,best={},nil,math.huge
    for i=0,r:GetGridSize()-1 do
        local v=r:GetGridPosition(i)
        if canStand(r,v) then
            cells[#cells+1]=v
            local d=(v-center):LengthSquared()
            if d<best then origin,best=v,d end
        end
    end
    if cfg.player then origin=Vector(cfg.player[1],cfg.player[2]) end
    assert(origin and canStand(r,origin),"player start is blocked")
    local spots=rules.positions(cells,origin,#plan.enemies,cfg.spawns)
    if cfg.spawns then
        for j,v in ipairs(spots) do assert(canStand(r,v),"NPC start is blocked: "..j) end
    end
    return origin,spots
end

local function deploy(p,t)
    local r=game:GetRoom()
    assert(choseStage() and (cfg.room=="start" or layout()==cfg.room),"wrong room "..layout())
    assert(hp(p)==6 and p:GetDamageCooldown()==0 and not p:IsDead(),"unclean player start")
    local origin,spots=place(r)
    -- Keep the grid, remove all original actors, drops and residual shots.
    local removed=0
    for _,e in ipairs(Isaac.GetRoomEntities()) do
        if e:ToNPC() or e.Type==2 or e.Type==4 or e.Type==5 or e.Type==7 or e.Type==9 then
            e:Remove()
            removed=removed+1
        end
    end
    p.Position,p.Velocity=origin,Vector.Zero
    local i=stats.n+1
    for j,e in ipairs(plan.enemies) do
        local obj=game:Spawn(e[1],e[2],spots[j],Vector.Zero,nil,e[3],rules.seed(cfg,i,j))
        assert(obj and obj:Exists() and obj:ToNPC(),"missing NPC "..j)
        local id=("%d.%d.%d"):format(obj.Type,obj.Variant,obj.SubType)
        log("spawn i=%d j=%d npc=%s pos=%.0f,%.0f seed=%s",i,j,id,
            obj.Position.X,obj.Position.Y,tostring(obj.InitSeed))
        if obj.Type~=e[1] or obj.Variant~=e[2] or obj.SubType~=e[3] then
            -- Some bosses roll a different subtype even with a fixed spawn seed.
            -- Discard the entire unopened room, including any spawned children.
            retries,rejected=retries+1,rejected+1
            log("reject i=%d try=%d j=%d actual=%s expected=%d.%d.%d",i,retries,j,id,e[1],e[2],e[3])
            assert(retries<10,"too many NPC replacements "..id)
            state="next"
            return
        end
        assert(obj:IsActiveEnemy(false) or obj:CanShutDoors(),"inactive NPC "..id)
    end
    r:SetClear(false)
    retries=0
    driver.reset()
    round=rules.newRound(t,Isaac.GetTime(),hp(p))
    state="fight"
    clock:setRate(cfg.speed)
    log("start i=%d run=%s room=%s stage=%d.%d count=%d seed=%d pos=%d,%d hp=%d removed=%d tick=%d",
        i,game:GetSeeds():GetStartSeedString():gsub(" ",""),layout(),plan.stage,plan.stageType,
        #spots,rules.seed(cfg,i,1),origin.X,origin.Y,round.hp,removed,t)
end

local function observe(p)
    local t=game:GetFrameCount()
    local lost=rules.observe(round,t,hp(p))
    if lost then
        local recent=round.request and t-round.request<=2
        log("loss i=%d frame=%d amount=%d hp=%d source=%s flags=%s",stats.n+1,t-round.start,lost,round.hp,
            recent and round.source or "-",recent and tostring(round.flags) or "-")
    end
end
mod:AddCallback(C.MC_ENTITY_TAKE_DMG,function(_,p,amount,flags,source)
    if round then
        round.requests=round.requests+1
        round.request=game:GetFrameCount()
        round.flags=flags
        round.source=source and ("%d.%d"):format(source.Type,source.Variant) or "-"
    end
end,EntityType.ENTITY_PLAYER)

local function complete(result,ticks,ms)
    local r=round
    rules.add(stats,r,result,ticks)
    log("round i=%d result=%s frames=%d ms=%d hits=%d lost=%d hp=%d requests=%d decisions=%d",
        stats.n,result,ticks,ms,r.hits,r.lost,r.hp,r.requests,r.decisions)
    round,state=nil,"next"
    driver.hold()
    clock:setRate(1)
end
local function cleared()
    if not game:GetRoom():IsClear() then return false end
    for _,e in ipairs(Isaac.GetRoomEntities()) do
        if e:ToNPC() and not e:IsDead() and not e:HasEntityFlags(EntityFlag.FLAG_FRIENDLY)
            and (e:IsActiveEnemy(false) or e:CanShutDoors()) then return false end
    end
    return true
end
-- A separate opt-in stream. Include even NPCs outside the pilot's hazard
-- radius. Each row is type.variant, seed, x, y, vx, vy, size, owner, link, collision.
local function track(p,t)
    local list,health={},{}
    for _,e in ipairs(Isaac.GetRoomEntities()) do
        if e:ToNPC() and e:Exists() and not e:IsDead() then
            local parent=e.Parent or e.SpawnerEntity
            list[#list+1]=("%d.%d,%s,%.2f,%.2f,%.2f,%.2f,%.1f,%s,%s,%d"):format(
                e.Type,e.Variant,tostring(e.InitSeed),e.Position.X,e.Position.Y,e.Velocity.X,e.Velocity.Y,
                e.Size,parent and parent:Exists() and tostring(parent.InitSeed) or "0",e.Parent and "p" or "s",
                e.EntityCollisionClass)
            health[#health+1]=("%.2f"):format(e.HitPoints)
        end
    end
    log("track i=%d t=%d px=%.2f py=%.2f vx=%.2f vy=%.2f delay=%.2f hp=%d health=%s data=%s",
        stats.n+1,t-round.start,p.Position.X,p.Position.Y,p.Velocity.X,p.Velocity.Y,p.FireDelay,hp(p),
        table.concat(health,","),table.concat(list,"|"))
end
local function fight(p,t)
    assert(clock.rate==cfg.speed,"training rate changed")
    observe(p)
    if cfg.trackNpcs then track(p,t) end
    local isClear=t>round.start and cleared()
    local result,frames,ms=rules.outcome(round,t,Isaac.GetTime(),p:IsDead() or round.hp<=0,
        isClear,cfg.timeout*30)
    if result then
        complete(result,frames,ms)
    elseif isClear or not p:AreControlsEnabled() or p:IsHoldingItem() then
        driver.hold()
    else
        driver.step(game,p)
        round.decisions=round.decisions+1
    end
end

local function update()
    local t=game:GetFrameCount()
    if state=="restart" then
        assert(Isaac.GetTime()<deadline,"restart timeout")
        return
    end
    if state=="next" then
        if clock.inside then return end
        state,deadline="restart",Isaac.GetTime()+10000
        Isaac.ExecuteCommand("restart 0")
        return
    end
    assert(game:GetNumPlayers()==1,"single player required")
    local p=Isaac.GetPlayer(0)
    if state=="fight" then fight(p,t) return end
    assert(Isaac.GetTime()<deadline,"setup timeout: "..state)
    if state=="stage" and t-born>=4 then
        state,born="room",t
        if not choseStage() then Isaac.ExecuteCommand("stage "..cfg.stage) end
    elseif state=="room" and t-born>=4 then
        assert(choseStage(),"stage not available")
        state,entered="enter",nil
        if plan.roomCommand then
            Isaac.ExecuteCommand(plan.roomCommand)
        else
            entered=t
        end
    elseif state=="enter" and entered and t>entered and p:AreControlsEnabled() then
        deploy(p,t)
        if round then fight(p,t) end
    end
end
mod:AddCallback(C.MC_POST_UPDATE,function()
    if active and not game:IsPaused() then safe(update) end
end)
mod:AddCallback(C.MC_INPUT_ACTION,function(_,entity,hook,action)
    if active and entity and entity.Type==EntityType.ENTITY_PLAYER and not game:IsPaused() then
        return driver.input(hook,action)
    end
end)
mod:AddCallback(C.MC_POST_GAME_END,function()
    if active then stop("abort","game_ended") end
end)

local draw=include("arena_hud")
local function pressed(key)
    return Input.IsButtonTriggered(key,0) or Input.IsButtonPressed(key,0)
end
local wasStart,wasStop=false,false
mod:AddCallback(C.MC_POST_RENDER,function()
    if game:IsPaused() or not (available or active) then return end
    local go,cancel=pressed(Keyboard.KEY_F2),pressed(Keyboard.KEY_F3)
    if active and cancel and not wasStop then
        stop("abort","manual")
    elseif not active and go and not wasStart then
        safe(start)
    end
    wasStart,wasStop=go,cancel
    draw(cfg,plan,state,active,stats,round,message,clock.reason)
end)
log("loaded version=0.1.4")
