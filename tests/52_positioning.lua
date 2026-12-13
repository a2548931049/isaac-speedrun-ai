local Danger=include("speedrun_ai.danger")
local Pilot=include("speedrun_ai.pilot")
local Aim=include("speedrun_ai.aim")
local cfg=include("speedrun_ai.config")
local E=EntityType

local function reset()
    local p,r=fakePlayer(),fakeRoom()
    world.p,world.room,world.level,world.entities,world.time=p,r,fakeLevel(),{},1
    r.clear=false
    return Pilot.new(cfg),p
end

do
    local s={fight=true,time=1,p={x=320,y=280,r=10,vx=0,vy=0,inv=0},build={moveSpeed=9},hazards={}}
    for i=1,6 do
        s.hazards[i]={id=i,x=380,y=280,vx=-8,vy=0,r=5,hazard="shot",weight=1}
    end
    Danger.prepare(s,{},cfg)
    check("A parallel volley leaves an open side",s.volley and not s.surrounded)
    local radius=s.steps[4][1].r
    for i=1,3 do s.hazards[i].x,s.hazards[i].vx=260,8 end
    Danger.prepare(s,{},cfg)
    check("Opposing volleys preserve hit radius",s.surrounded and s.steps[4][1].r==radius)
    s.recovery={x=280,y=240}
    Danger.prepare(s,{},cfg)
    check("Emergency recovery keeps its movement goal",not s.surrounded)
    s.recovery=nil
    s.build.melee=true
    Danger.prepare(s,{},cfg)
    check("A melee build keeps its approach",not s.volley and not s.surrounded)
end

do
    local ai,p=reset()
    world.entities={fakeEntity(E.ENTITY_HORF,490,322)}
    local c=ai:tick(Game(),p)
    local f,s=c.target,ai.frame
    s.launchX,s.launchY=0,0
    local m={held=0,dry=0}
    local x,y=Aim.fire(s,ai.arena,m,f)
    check("Hold a slow tear that would miss laterally",x==0 and y==0)
    s.launchY=2.5
    x,y=Aim.fire(s,ai.arena,m,f)
    check("Release immediately when launch drift aligns",x==1 and y==0)
    s.launchY=0
    local fired
    for t=1,9 do
        x,y=Aim.fire(s,ai.arena,m,f)
        if x~=0 or y~=0 then fired=t break end
    end
    check("An imperfect firing lane never blocks indefinitely",fired and fired<=9)
end

do
    local ai,p=reset()
    p.Position,p.MoveSpeed=Vector(80,280),0.8
    local h=fakeEntity(E.ENTITY_BOMB,320,200)
    h.Variant,h.FrameCount,h.IsFetus,h.RadiusMultiplier=BombVariant.BOMB_SUPERTROLL,0,false,1
    h.ToBomb=function(self) return self end
    world.entities={h}
    local c=ai:tick(Game(),p)
    check("Escape toward open space alongside the wall",c.action=="escape" and c.my>0.9 and ai.mem.turn)
    local shot=fakeEntity(E.ENTITY_PROJECTILE,80,336)
    shot.HasProjectileFlags=function() return false end
    shot.Velocity=Vector(0,-8)
    world.entities[2],world.time=shot,2
    ai:tick(Game(),p)
    check("A new projectile interrupts a committed turn",ai.frame.steps and #ai.frame.steps[3]>0)
end

-- A simultaneous speed and damage budget prevents a stationary evasion
-- policy from looking good just because the player survives the test.
local bench=dofile(TEST_ROOT.."/bench/scenes.lua")
local frames,clears,damage=0,0,0
for seed=1001,1004 do
    for _,scene in ipairs({"sidestep","pursuit","cover","swarm"}) do
        local row=bench(scene,seed)
        frames=frames+row.ticks
        clears=clears+(row.clear and 1 or 0)
        damage=damage+row.damage
    end
end
check(("Four speeds, four fights: %d frames, %d hits taken"):format(frames,damage),
    clears==16 and frames<=16*125 and damage==0)
local shell=bench("shell",1012)
check("Take a short firing window without touching the Host",shell.clear and shell.damage==0 and shell.ticks<90)

local clean=0
for seed=1001,1008 do
    local r=bench("waves",seed)
    if r.clear and r.damage==0 then clean=clean+1 end
end
check("Avoid repeated converging volleys across speed classes",clean>=6)
for _,seed in ipairs({103,104}) do
    local r=bench("hunter",seed)
    check("Break pursuit and return to the plate from either wall "..seed,r.clear and r.damage==0)
end
