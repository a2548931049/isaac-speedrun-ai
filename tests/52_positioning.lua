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
    local Motion=include("speedrun_ai.motion")
    local ai,p=reset()
    world.entities={fakeEntity(E.ENTITY_GAPER,480,280)}
    local f=ai:tick(Game(),p).target
    local s,a=ai.frame,ai.arena
    local free,hits=Motion.continuations(s,a,320,280,0,0,10,f)
    check("Open space permits all eight continuations",free==8)
    check("Predict two aligned attacks after a dodge",Aim.followUp(s,a,f,320,280,0,0)==2 and hits>0)
    check("A blocked line loses both follow-up opportunities",Aim.followUp(s,a,f,320,180,0,0)==0)
    local _,_,advance=Motion.continuations(s,a,320,280,0,0,10,nil,{x=560,y=280})
    check("Recover toward an exit after dodging",advance>20)
    s.hazards={{x=320,y=110,vx=0,vy=10,r=5,id=42,weight=1,hazard="shot"}}
    s.time,s.urgent=3,true
    Danger.prepare(s,{},cfg)
    check("One projectile does not trigger extra combat search",not s.followThrough)
    check("A later projectile closes previously open directions",Motion.continuations(s,a,320,280,0,0,10,f)<free)
    for i=2,6 do
        s.hazards[i]={x=320,y=400,vx=0,vy=i%2==0 and -10 or 10,r=5,id=i,weight=1,hazard="shot"}
    end
    Danger.prepare(s,{},cfg)
    check("Expand under converging fire",s.followThrough)
    s.time=4
    Danger.prepare(s,{},cfg)
    check("Skip expansion on intermediate frames",not s.followThrough)
end

-- Short probes anchored to XR76 7ZT1. Enemy paths between observations
-- are interpolated assumptions, not a full reconstruction of the room.
do
    local movement=dofile(TEST_ROOT.."/bench/movement.lua")
    local function foe(kind,x,y,vx,vy,hp)
        local e=fakeEntity(kind,x,y)
        e.HitPoints,e.Velocity=hp,Vector(vx,vy)
        world.entities[#world.entities+1]=e
        return e
    end
    local function run(ai,p,n,hazard,start)
        local gap=math.huge
        local room=world.room
        room.blocks={}
        for t=1,n do
            world.time,room.frame=t,t
            if t==start then hazard.Velocity=Vector(-7.6,-0.3) end
            movement.step(p,ai:tick(Game(),p),room)
            for _,e in ipairs(world.entities) do
                local scale=e==hazard and e.Type==E.ENTITY_GURGLING and 0.5 or 1
                e.Position=Vector(e.Position.X+scale*e.Velocity.X,e.Position.Y+scale*e.Velocity.Y)
            end
            if hazard then
                gap=math.min(gap,math.sqrt((p.Position.X-hazard.Position.X)^2+(p.Position.Y-hazard.Position.Y)^2))
            end
        end
        return gap
    end
    local ai,p=reset()
    p.Position,p.Velocity=Vector(232,410),Vector(1.2,0)
    local roll=foe(E.ENTITY_GURGLING,287,388,-10.6,-0.2,14.5)
    roll.IsBoss=function() return true end
    foe(E.ENTITY_GURGLING,245,331,2.3,3.7,7.5).IsBoss=roll.IsBoss
    check("Keep an exit from a slower-than-reported charge at the bottom wall",run(ai,p,8,roll)>25)
    ai,p=reset()
    p.Position,p.Velocity,p.MaxFireDelay=Vector(92,267),Vector(-0.7,2.6),6.7
    local needle=foe(E.ENTITY_NEEDLE,120,320,0,0,18)
    needle.IsVulnerableEnemy=function() return false end
    foe(E.ENTITY_MAW,125,195,-3.2,0.4,6)
    check("Keep away from a stationary Needle while aiming elsewhere",run(ai,p,18,needle,12)>34)
    ai,p=reset()
    p.Position=Vector(92,392)
    foe(E.ENTITY_GAPER,210,394,-4,0,10)
    foe(E.ENTITY_GAPER,88,240,0,4,10)
    run(ai,p,12)
    check("Leave two walls behind when chased into a corner",p.Position.X>110 and p.Position.Y<370)
    ai,p=reset()
    world.room.kind=RoomType.ROOM_BOSS
    p.Position=Vector(320,370)
    for _,pos in ipairs({{320,425},{320,135},{55,280},{585,280}}) do
        local hand=foe(E.ENTITY_MOM,pos[1],pos[2],0,0,645)
        hand.IsVulnerableEnemy=function() return false end
        hand.EntityCollisionClass=0
    end
    run(ai,p,5)
    for _=1,20 do movement.step(p,{},world.room) end
    check("Coast outside the initial stomp when controls are interrupted",
        (p.Position.X-320)^2+(p.Position.Y-280)^2>60^2)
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
do
    -- MPSQ MHSA t32..36. The measured 7.1/tick charge gains speed
    -- on every update. A constant-velocity forecast is late.
    local ai,p=reset()
    p.Position=Vector(156.6,276.4)
    local h=fakeEntity(E.ENTITY_LEECH,160,333.3)
    h.Size,h.Variant,h.HitPoints,h.Velocity=13,2,25,Vector(0,-7.1)
    world.entities={h}
    local function read(t)
        world.time=t
        ai:tick(Game(),p)
        return ai.frame.foes[1]
    end
    local f=read(32)
    check("Track accelerating vertical rush without changing aim velocity",
        f.pathY and math.abs(f.pathY[4]-297.8)<1 and f.vy==-7.1 and ai.frame.chargeThreat and not f.boom)
    h.Position,h.Velocity=Vector(280,280),Vector(-9,0)
    h.HitPoints=7
    f=read(33)
    check("Predict sideways charge and potential blast",f.pathX[4]<244 and f.boom)
    h.Velocity=Vector(-3.9,0)
    check("Do not accelerate steady wandering",not read(34).pathX)
    h.Velocity,h.Variant=Vector(0,8),0
    f=read(35)
    check("Do not apply Holy Leech model to regular Leech",not f.pathX and not f.boom)
    h.Variant=2
    ai.cfg=setmetatable({attackWindows=false},{__index=cfg})
    check("Charge prediction respects attackWindows",not read(36).pathX)
end
for seed=1,32 do
    local edge=bench("host-edge",seed)
    check("Bait the Host past the grazing line "..seed,edge.clear and edge.hits==4 and edge.damage==0)
end

do
    -- Isaac Arena, MGZ4 VT28. The orbiting NPC has a real parent but
    -- is not itself a valid target. Both velocity readings were zero.
    local ai,p=reset()
    p.Position=Vector(153.65,210.79)
    local parent=fakeEntity(E.ENTITY_LEECH,200.02,241.87)
    parent.Variant,parent.Velocity,parent.Exists=2,Vector(0.01,-13.18),function() return true end
    local fly=fakeEntity(E.ENTITY_ETERNALFLY,178.41,245.30)
    fly.Parent=parent
    fly.CanShutDoors=function() return false end
    fly.IsVulnerableEnemy=fly.CanShutDoors
    world.entities={fly,parent}
    local function observe(t)
        world.time=t
        ai:tick(Game(),p)
        for _,h in ipairs(ai.frame.hazards) do if h.id==fly.InitSeed then return h end end
        error("missing fly contact hazard")
    end
    observe(108)
    parent.Position,parent.Velocity=Vector(200.02,228.46),Vector(0,-13.41)
    fly.Position=Vector(177.11,234.39)
    local h=observe(109)
    check("Parent motion and relative turn predict frame 111",
        (h.pathX[2]-177.33)^2+(h.pathY[2]-212.52)^2 < 4^2 and h.vx==0 and h.vy==0)
    local function noDrift(t)
        local v=observe(t)
        return v.pathX and v.pathX[2]==v.x
    end
    fly.Position=Vector(181,235)
    check("Skipped observations discard relative drift",noDrift(111))
    parent.InitSeed=888
    fly.Position=Vector(186,234)
    check("Different parent discards relative drift",noDrift(112))
    fly.InitSeed=777
    fly.Position=Vector(190,235)
    check("Different child discards relative drift",noDrift(113))
    fly.Position=Vector(222,243)
    check("A jump in position breaks the fly track",noDrift(114))
    parent.Variant=0
    check("An unrelated parent does not use the fit",not observe(115).pathX)
    fly.Parent=nil
    check("Standalone flies retain their own velocity",not observe(116).pathX)
end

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
