local Pilot=include("speedrun_ai.pilot")
local Sense=include("speedrun_ai.sense")
local Build=include("speedrun_ai.build")
local Arena=include("speedrun_ai.arena")
local cfg=include("speedrun_ai.config")
local E=EntityType

local function reset()
    local p,r=fakePlayer(),fakeRoom()
    world.p,world.room,world.level,world.entities,world.time,world.paused=p,r,fakeLevel(),{},1,false
    return Pilot.new(cfg),p,r
end

do
    local ai,p,r=reset()
    r.clear=false
    p.Position=Vector(320,240)
    r:put(7,2,GridEntityType.GRID_ROCKT,GridCollisionClass.COLLISION_SOLID)
    for t=1,7 do
        world.time=t
        check("No optional rock before engine clear "..t,ai:tick(Game(),p).use~="bomb")
    end
    world.time,r.clear=8,true
    check("Optional job resumes after clear",ai:tick(Game(),p).use=="bomb")
    local function charge(id)
        local b=fakeEntity(E.ENTITY_BOMB,320,240)
        b.InitSeed,b.FrameCount,b.RadiusMultiplier=id,1,1
        b.ToBomb=function(self) return self end
        return b
    end
    local shot=fakeEntity(E.ENTITY_PROJECTILE,440,280)
    shot.Velocity=Vector(-6,0)
    world.entities,world.time={charge(61),shot},9
    ai:tick(Game(),p)
    check("A newly placed charge leaves a sidestep window",ai.frame.incoming and ai.frame.bombs[1].safeFor==25)
    world.entities,world.time={charge(62),shot},10
    ai:tick(Game(),p)
    check("Never transfer the placement window to a new entity",not ai.frame.bombs[1].safeFor)
    world.entities,world.time={charge(61),shot},34
    ai:tick(Game(),p)
    check("An old charge takes full priority",ai.frame.bombs[1].safeFor==0)
end

do
    local _,p,r=reset()
    local h=fakeEntity(E.ENTITY_COHORT,258,254)
    h.GetSprite=function(self) return self end
    h.GetAnimation=function() return "Jump" end
    h.GetFrame=function() return 7 end
    h.Size,h.Velocity,h.TargetPosition=40,Vector(1.1,0.1),Vector(0.981,-0.196)
    h.EntityCollisionClass=EntityCollisionClass.ENTCOLL_NONE
    world.entities={h}
    local function read(on)
        return Sense.read(Game(),r,p,Build.read(p),{attackWindows=on}).hazards
    end
    local spot=read(true)[1]
    check("Cohort landing follows the locked bearing",spot and spot.hazard=="landing"
        and math.abs(spot.pathX[15]-368)<6 and math.abs(spot.pathY[15]-234)<6)
    check("Do not predict disabled attack windows",#read(false)==0)
    h.TargetPosition=Vector(320,280)
    check("Never multiply a map coordinate as a unit direction",#read(true)==0)
end

local bench=dofile(TEST_ROOT.."/bench/scenes.lua")
do
    -- In 1.1041 a direct retreat to the right put the player on a
    -- single-file bridge, with no room to evade the next impact.
    local _,p,r=reset()
    for x=9,13 do
        for _,y in ipairs({3,5}) do r:put(x,y,GridEntityType.GRID_PIT,GridCollisionClass.COLLISION_PIT) end
    end
    local a=Arena.new(r,false)
    local depth=a:turnSpace()
    check("Keep a junction between the player and the pit bridge",
        depth[a:index(360,280)]==0 and depth[a:index(480,280)]==3)
    local air=Arena.new(r,true)
    check("Flying opens both sides of a pit bridge",air:turnSpace()[air:index(480,280)]==0)
end
do
    -- GXXS 4WJM, t144 -> 180 and t595 -> 622. Both arcs start
    -- outside the normal 14-tick dodge horizon.
    local _,p,r=reset()
    local h=fakeEntity(E.ENTITY_PROJECTILE,160.46,359.42)
    world.entities={h}
    h.HasProjectileFlags=function(_,flag) return flag==ProjectileFlags.EXPLODE end
    h.Velocity,h.SpawnerType=Vector(-1.04,-4.46),E.ENTITY_GURGLE
    h.Height,h.FallingSpeed,h.FallingAccel=-23,-22.24845,0.72
    local function read(on)
        return Sense.read(Game(),r,p,Build.read(p),{attackWindows=on})
    end
    p.Position=Vector(117,278)
    local hit=read(true).hazards[1].impact
    check("Gurgle ground strike at t180",hit and math.abs(hit.x-123.02)<1 and math.abs(hit.y-198.95)<1)
    h.Position,h.Velocity,h.SpawnerType=Vector(476.41,163.85),Vector(-4.99,-0.29),E.ENTITY_SPLASHER
    h.FallingSpeed,h.FallingAccel=-8,0.4
    p.Position=Vector(444,170)
    hit=read(true).strikes[1]
    check("Splasher impact at t622",hit.left==27 and math.abs(hit.x-341.64)<1 and math.abs(hit.y-155.99)<1)
    check("Impact prediction honors attackWindows",not read(false).hazards[1].impact)
end
for scene,ids in pairs({chase={1,2,15,16},evac={1,2,3,4,65,66},cohort={27,28,35,36},
                       waves={1012,1028,1057,1072,1093},cross={1064,8016},
                       fuse={1,2,17,36},arc={1,2,35,50,88}}) do
    for _,id in ipairs(ids) do
        local row=bench(scene,id)
        check("Escape and survive "..scene.." #"..id,row.clear and row.damage==0)
    end
end

for _,n in ipairs({1,18,40,49,65,80}) do
    local row=bench("blocked",n)
    check("Clear both protected spiders "..n,row.clear and row.damage==0 and row.hits==6)
    check("Break only the required obstructions "..n,row.broken==(row.variant==1 and 0 or 2))
end

do
    local ai,p,r=reset()
    r.clear=false
    r:put(3,4,GridEntityType.GRID_TNT,GridCollisionClass.COLLISION_OBJECT)
    local shot=fakeEntity(E.ENTITY_TEAR,270,280)
    shot.Size,shot.Velocity=5,Vector(-10,0)
    world.entities={fakeEntity(E.ENTITY_MINISTRO,80,160),shot}
    ai:tick(Game(),p)
    local function warning()
        world.time=world.time+1
        ai:tick(Game(),p)
        for _,h in ipairs(ai.frame.hazards) do
            if h.hazard=="landing" and h.x==160 then return true end
        end
        return false
    end
    check("Tear in flight toward TNT",warning())
    shot.Velocity=Vector(10,0)
    check("A receding tear does not trigger an alert",not warning())
    shot.Velocity,shot.Position=Vector(-10,0),Vector(270,340)
    check("A different firing lane is safe",not warning())
end
