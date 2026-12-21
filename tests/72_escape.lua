local Arena=include("speedrun_ai.arena")
local Pilot=include("speedrun_ai.pilot")
local Forecast=include("speedrun_ai.forecast")
local cfg=include("speedrun_ai.config")
local E=EntityType

do
    local r=fakeRoom()
    local function block(i,j) r:put(i,j,GridEntityType.GRID_PIT,GridCollisionClass.COLLISION_PIT) end
    for j=3,6 do block(4,j) block(6,j) end
    local p,e={x=240,y=280,r=10},{x=240,y=240,r=13}
    check("Don't back into a through passage",not Arena.new(r,false):laneRetreat(p,e))
    block(5,6)
    local a=Arena.new(r,false)
    local x,y=a:laneRetreat(p,e)
    check("Keep shooting room after the pursuer enters the lane",x==0 and y==1)
    check("Flying builds can cross the pits",not Arena.new(r,true):laneRetreat(p,e))
    check("The lane is wider than two small bodies",not a:laneRetreat(p,{x=240,y=240,r=8}))
    check("The enemy is between Isaac and the back wall",not a:laneRetreat(p,{x=240,y=320,r=13}))
    check("Keep the exit if pursuit hasn't reached the lane",not a:laneRetreat(p,{x=240,y=200,r=13}))
    local last={x=240,y=328,r=10}
    check("Hold the far end only when the enemy is behind",not a:laneRetreat(last,{x=240,y=329,r=13}))
    check("At the last cell, keep the full gap",a:laneRetreat(last,{x=240,y=304,r=13})==0)

    local function guards(hp1,hp2)
        local player=fakePlayer()
        player.Position=Vector(240,200)
        local first,second=fakeEntity(E.ENTITY_GLOBIN,320,200),fakeEntity(E.ENTITY_GLOBIN,365,205)
        first.HitPoints,second.HitPoints=hp1,hp2
        r.clear=false
        world.p,world.room,world.level,world.entities,world.time,world.paused=player,r,fakeLevel(),{first,second},700,false
        local ai=Pilot.new(cfg)
        ai:tick(Game(),player)
        return ai.frame.deadEnds and ai.frame.deadEnds[5+3*15]==1
    end
    check("A weak leader does not hide a healthy pursuer",guards(1,12))
    check("The same entrance is guarded in reverse order",guards(12,1))
    check("An easy pair does not force a detour",not guards(1,1))
end

do
    local function pass(vy,drift,windows)
        local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
        p.Position,p.Velocity=Vector(200,298),Vector(0,vy)
        r.clear,r.kind=false,RoomType.ROOM_BOSS
        local e=fakeEntity(E.ENTITY_FAMINE,344,300)
        e.Size,e.Velocity,e.TargetPosition=25,Vector(-14.4,drift),Vector(0,0)
        e.IsBoss=function() return true end
        e.GetSprite=function(self) return self end
        e.GetAnimation=function() return "AttackDash" end
        e.GetFrame=function() return 1 end
        world.p,world.room,world.level,world.entities,world.time,world.paused=p,r,l,{e},1500,false
        local ai=Pilot.new(setmetatable({attackWindows=windows~=false},{__index=cfg}))
        ai:tick(Game(),p)
        return ai.frame.foes[1]
    end
    local f=pass(-3,-4.8)
    check("Preserve the rider's measured velocity",f.vy==-4.8 and f.vx==-14.4)
    check("Continue the horizontal pass",f.pathX and math.abs(f.pathX[8]-228.8)<0.01)
    check("A transverse kick must decay",f.pathY and math.abs(f.pathY[8]-288)<0.01)
    check("No short cut before a sidestep is established",not pass(-0.2,-4.8).pathX)
    check("Ordinary bob remains linear",not pass(-3,-1.8).pathX)
    check("No commitment when moving the other way",not pass(3,-4.8).pathX)
    check("No kick model if attack cues are disabled",not pass(-3,-4.8,false).pathX)
end

do
    local f={type=E.ENTITY_FATTY,variant=0}
    Forecast.observe(f,"AttackHori",1)
    check("An observed Fatty windup allows an early sidestep",f.pushIn==21)
    local shove=include("speedrun_ai.shove")
    local hopper={hazard="body",id=12,hopMark=200,hopY=280,hopFrame=10}
    local s={p={},build={moveSpeed=8.7},hazards={hopper}}
    local function declines(h)
        s.hazards[2]=h
        local x,y=shove(s,nil,0.3,0.4)
        return x==0.3 and y==0.4
    end
    check("Do not override an unrelated landing",declines({hazard="landing",sourceId=13}))
    check("Do not confuse different landing discs",declines({hazard="landing",r=16,x=240,y=280}))
    check("Never override the projectile planner",declines({hazard="shot"}))
    check("Leave a mixed group to normal combat",declines({hazard="body",id=13}))
    hopper.hopFrame=7
    check("Wait for possible deflection",declines({hazard="landing",sourceId=12}))
    hopper.hopFrame,hopper.d=6,110
    check("Do not discard a close launch buffer in a group",
        declines({hazard="body",id=14,hopMark=200,hopFrame=12}))

    -- A second landing can be sensed while its body is still out of
    -- range. Check the path itself, not just the existence of a warning.
    s.p={x=320,y=280,vx=0,vy=0,r=10}
    s.push={pushIn=0}
    hopper.x,hopper.y,hopper.vx,hopper.vy,hopper.r=200,280,0,0,13
    local a=Arena.new(fakeRoom(),false)
    local function drive(vx,vy,x,y) return 5*x,5*y end
    local function avoid(x,gap)
        local h={hazard="landing",sourceId=13,x=x,y=280,r=13,pathX={},pathY={}}
        for t=1,6 do
            if t~=gap then h.pathX[t],h.pathY[t]=x,280 end
        end
        s.hazards[2]=h
        return shove(s,a,1,0,drive,{{-1,0}})
    end
    check("Respect an incoming path even when the body is out of range",avoid(350)==-1)
    check("A partial forecast must not be interpolated",avoid(350,3)==1)
    check("A distant landing preserves the normal input",avoid(490)==1)
end

do
    local puff=dofile(TEST_ROOT.."/bench/puff.lua")
    local approach=dofile(TEST_ROOT.."/bench/approach.lua")
    for _,seed in ipairs({205,651,1226,1334,1576,1851,1963,2108,2274}) do
        local row=puff(seed,false)
        check("Pushed Hopper and player #"..seed,row.gap>0 and row.damage==0)
    end
    for _,case in ipairs({{"hoppers",785},{"hop-mix",314},{"hop-mix",423},
        {"hop-mix",1562},{"hop-mix",1647},{"hop-mix",2642},{"hop-mix",2894},{"hoppers",3606},
        {"hop-mix",3951}}) do
        local row=approach(case[1],case[2],false)
        check("Moving Hoppers #"..case[2],row.gap>0 and row.damage==0)
    end
end

do
    local burst=dofile(TEST_ROOT.."/bench/burst.lua")
    for _,seed in ipairs({1263,1296,1494}) do
        local row=burst(seed,true)
        check("Turn before braking at a blocked exit #"..seed,row.nearest>=40 and row.fireGap>0)
    end
end
