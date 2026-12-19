-- Use the real Arena command handler and driver with read-only synthetic
-- observations. A closed target stays closed: no simulated activation rule.
return function(command,version,speed,expectedWake)
    local rules=include("arena_logic")
    local driver=include("arena_pilot")
    local cfg=include("arena_settings")
    local plan=rules.validate(cfg)
    assert(cfg.aiVersion==version and cfg.speed==speed and cfg.trackNpcs and not cfg.autoStart)
    local initial=Vector(cfg.player[1],cfg.player[2])
    local spots=rules.positions({},initial,#plan.enemies,cfg.spawns)
    local parsed,console=rules.parse(command,cfg)
    local preserved=parsed.player~=nil and parsed.spawns~=nil
        and parsed.player[1]==initial.X and parsed.player[2]==initial.Y and #parsed.spawns==#spots
    for i,spot in ipairs(spots) do
        preserved=preserved and parsed.spawns[i][1]==spot.X and parsed.spawns[i][2]==spot.Y
    end
    assert(console.roomCommand==plan.roomCommand and console.label==plan.label
        and console.stage==plan.stage and console.stageType==plan.stageType and parsed.speed==speed)
    local loadModule=include
    include=function(name)
        if name=="arena_clock" then return {setRate=function() end} end
        if name=="arena_hud" then return function() end end
        if name=="arena_pilot" then return driver end
        return loadModule(name)
    end
    Game().Challenge=0
    Isaac.ExecuteCommand=function() error("Offline check must never issue an engine command") end
    include("main")
    callbacks[ModCallbacks.MC_POST_GAME_STARTED](nil,false)
    local answer=callbacks[ModCallbacks.MC_EXECUTE_CMD](nil,"arena",command)
    assert(answer and answer:match("^Ready"),answer)
    local result={consoleReady=true, fixedAfterConsole=preserved, firstFire="n/a", testedTicks=0}
    local kind=plan.enemies[1][1]
    if kind~=EntityType.ENTITY_COD_WORM and kind~=EntityType.ENTITY_HOST then return result end
    local p,r=world.p,world.room
    p.Position,p.FireDelay=initial,0
    world.level.stage=plan.stage
    r.clear=false
    local target=fakeEntity(kind,spots[1].X,spots[1].Y)
    target.Size,target.HitPoints=14,20
    target.IsVulnerableEnemy=function() return false end
    target.CanShutDoors=function() return true end
    -- Intentionally isolate the firing decision. Visibility stays open
    -- even for a Host; the distinct corner geometry is tested by host-edge.
    function r:CheckLine() return true end
    world.entities={target}
    driver.reset()
    result.firstFire="none"
    local A,H=ButtonAction,InputHook
    local function axis(key) return driver.input(H.GET_ACTION_VALUE,key) end
    for t=1,120 do
        world.time,r.frame=t,t
        driver.step(Game(),p)
        result.testedTicks=t
        local sx=axis(A.ACTION_SHOOTRIGHT)-axis(A.ACTION_SHOOTLEFT)
        local sy=axis(A.ACTION_SHOOTDOWN)-axis(A.ACTION_SHOOTUP)
        if sx~=0 or sy~=0 then
            assert((spots[1].X-initial.X)*sx+(spots[1].Y-initial.Y)*sy>0)
            result.firstFire=t
            break
        end
    end
    if kind==EntityType.ENTITY_COD_WORM and expectedWake then
        assert(result.firstFire~="none","Cod Worm activation signal is absent")
    else
        assert(result.firstFire=="none","Unexpected shot at a closed target")
    end
    return result
end
