local G,R,E,K,C=GridEntityType,RoomType,EntityType,PickupVariant,CollectibleType
local Pilot,Route,Build=include("speedrun_ai.pilot"),include("speedrun_ai.route"),include("speedrun_ai.build")
local cfg=include("speedrun_ai.config")

local function setup()
    local ai,p,r,l=Pilot.new(cfg),fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.entities,world.paused=p,r,l,{},false
    p.Position=Vector(120,280)
    return ai,p,r,l
end
local function run(ai,n)
    local c
    for i=1,n do
        world.time,world.room.frame=world.time+1,world.room.frame+1
        c=ai:tick(Game(),world.p)
    end
    return c
end
local function wall(r,col,kind)
    for j=1,7 do r:put(col,j,G.GRID_PIT,GridCollisionClass.COLLISION_PIT) end
    if kind then r:put(col,4,kind,GridCollisionClass.COLLISION_SOLID) end
end
local function bossDoor(r,l)
    l:add(85,1,R.ROOM_BOSS)
    r:door(2,85,R.ROOM_BOSS,false)
end

do
    local angel=dofile(TEST_ROOT.."/bench/angel.lua")
    local quality=world.quality
    world.quality={}
    for _,seed in ipairs({1,2,3,4,7,38,67,79,98,135,148,167,188}) do
        local row=angel(seed)
        check("Reach an angel item through exactly one affordable lock, or leave without keys #"..seed,row.clear)
    end
    world.quality=quality
    local ai,p,r,l=setup()
    bossDoor(r,l)
    p.keys=2
    wall(r,8,G.GRID_WALL)
    check("A real wall never accepts a key",run(ai,8).action~="unlock")
end

-- 2BZB RRR9, fourth floor. Both plates require more than a single
-- straight crossing. Enter from all four directions at different speeds.
local islands=dofile(TEST_ROOT.."/bench/islands.lua")
for seed=1,16 do
    local row=islands(seed)
    check("Reach both island plates "..seed,row.plates==2 and row.clear and row.damage==0)
end

-- 1.471 connects two double bridges through a single timed junction.
-- Include both directions and withhold the initial countdown in one run.
local bridge=dofile(TEST_ROOT.."/bench/bridge.lua")
for seed=1,12 do
    local row=bridge(seed)
    check("Reach the selected bridge exit without contact "..seed,row.clear and row.damage==0)
end
local delayed=bridge(1,false,36)
check("Never force the bridge while the countdown is missing",
    delayed.wait>=30 and delayed.clear and delayed.damage==0)

-- DV17 YXX7. A Broken Gaping Maw has no grid collision of its own,
-- but Isaac cannot stand at its centre between two spike tiles.
do
    local ai,p,r=setup()
    p.Position,r.clear=Vector(160,280),false
    local mouth=fakeEntity(E.ENTITY_BROKEN_GAPING_MAW,240,280)
    mouth.IsActiveEnemy=function() return false end
    world.entities={mouth}
    r:put(7,4,G.GRID_PRESSURE_PLATE,0,0)
    for _,x in ipairs({4,6}) do
        r:put(x,4,G.GRID_SPIKES_ONOFF,0,1)
        local c=r.grids[4*r.w+x]
        c.Timeout,c.ToSpikes=50,function(self) return self end
    end
    run(ai,4)
    local costs=include("speedrun_ai.objectives").costs
    local cost=costs(ai.frame,ai.arena)
    check("Exclude occupied spike landing",cost[65]==1000 and not ai.mem.cross)
    mouth.EntityCollisionClass=EntityCollisionClass.ENTCOLL_NONE
    run(ai,1)
    check("Allow the landing after collision is gone",not costs(ai.frame,ai.arena)[65])
end

do
    local ai,p,r,l=setup()
    bossDoor(r,l)
    wall(r,8)
    r:put(4,5,G.GRID_ROCK,3)
    local c=run(ai,8)
    check("An unrelated rock cannot open the route",c.action~="bomb" and not c.use)
    wall(r,8,G.GRID_ROCK)
    ai:resetFloor()
    c=run(ai,8)
    check("Choose the stone connecting the two components",c.action=="bomb" and ai.mem.goal.rock==68)
    wall(r,10,G.GRID_ROCK)
    ai:resetFloor()
    c=run(ai,8)
    check("Do not spend the last bomb on a two-bomb path",c.action~="bomb")
    p.bombs=2
    ai:resetFloor()
    c=run(ai,8)
    check("Start with the first rock on a feasible path",c.action=="bomb" and ai.mem.goal.rock==68)
    wall(r,8,G.GRID_POOP)
    p.bombs=1
    ai:resetFloor()
    c=run(ai,8)
    check("Allow a free obstacle before a paid obstacle",c.action=="breakGrid" and ai.mem.goal.rockX==360)
end
do
    local ai,p,r,l=setup()
    r.kind=R.ROOM_BOSS
    r:put(11,4,G.GRID_TRAPDOOR,0)
    wall(r,8,G.GRID_POOP)
    local c=run(ai,33)
    check("Plan through a breakable to a trapdoor without doors",c.action=="breakGrid")
    r.grids[68]=nil
    check("Take the newly accessible exit",run(ai,10).action=="descend")
    r.grids[71]=nil
    wall(r,8,G.GRID_PIT)
    world.entities={fakeEntity(E.ENTITY_PICKUP,480,280)}
    world.entities[1].Variant=K.PICKUP_BIGCHEST
    p.card=Card.CARD_HANGED_MAN
    ai:resetRoom()
    check("Finish chest across a gap can justify flight",run(ai,19).action=="flight")
end
do
    local ai,p,r,l=setup()
    r.clear=false
    r:put(11,4,G.GRID_PRESSURE_PLATE,0,0)
    wall(r,8,G.GRID_LOCK)
    p.keys=1
    check("Unlock the route to a required pressure plate",run(ai,7).action=="unlock")
    r.grids[68]=nil
    check("Step on the plate after unlocking",run(ai,10).action=="plate")
end
do
    local ai,p,r,l=setup()
    bossDoor(r,l)
    r:door(1,85,R.ROOM_BOSS,false)
    p.Position=Vector(320,280)
    for col=1,13 do r:put(col,3,G.GRID_PIT,1) end
    r:put(7,3,G.GRID_ROCK,3)
    local c=run(ai,7)
    check("Use a second doorway to the same large room before bombing",c.action=="boss" and ai.mem.goal.slot==2)
    r.grids={}
    ai:resetRoom()
    c=run(ai,8)
    check("Prefer the nearer entrance when both are reachable",ai.mem.goal.slot==1)
    c=run(ai,49)
    check("Switch the door when actual movement is blocked",ai.route.counts["d:0:1"] and ai.mem.goal.slot==2)
end
do
    local _,p,r,l=setup()
    local s={p={x=320,y=280},stage=2,time=100,clear=true,build=Build.read(p)}
    l:add(85,1,R.ROOM_DEFAULT,true)
    l:add(86,2,R.ROOM_BOSS)
    l:add(83,3,R.ROOM_DEFAULT)
    local route=Route.new(l)
    l.index=85
    route:enter(l)
    r:door(0,84,R.ROOM_DEFAULT,false)
    r:door(2,86,R.ROOM_BOSS,false)
    route:choices(r,p,s,cfg)
    route:fail("d:1:2",s.time)
    l.index=84
    route:enter(l)
    r=fakeRoom()
    r:door(2,85,R.ROOM_DEFAULT,false)
    r:door(0,83,R.ROOM_DEFAULT,false)
    local first=route:choices(r,p,s,cfg)[1]
    check("Remember a failed edge from the neighbouring room",first.dest==3)
    s.time=181
    first=route:choices(r,p,s,cfg)[1]
    check("Reconsider transient failures after cooldown",first.dest==1 and first.action=="boss")
    for n=1,2 do
        l.index=85 route:enter(l)
        l.index=84 route:enter(l)
    end
    check("Break an observed A-B-A-B cycle while another branch is available",route:choices(r,p,s,cfg)[1].dest==3)
end
do
    local _,p,r,l=setup()
    local s={p={x=320,y=280},stage=2,time=100,clear=true,build=Build.read(p)}
    l:add(85,1,R.ROOM_DEFAULT,true)
    l:add(86,2,R.ROOM_BOSS,true)
    l:add(83,3,R.ROOM_DEFAULT)
    r:door(2,85,R.ROOM_DEFAULT,false)
    r:door(0,83,R.ROOM_DEFAULT,false)
    local route=Route.new(l)
    route:enter(l)
    local d=route:choices(r,p,s,cfg)[1]
    check("Recover the exit after teleporting away from a cleared boss",d.dest==1 and d.action=="advance")
    l:add(87,4,R.ROOM_BOSS)
    route=Route.new(l)
    route:enter(l)
    d=route:choices(r,p,s,cfg)[1]
    check("Traverse the first cleared XL boss room to the second boss",d.dest==1 and d.action=="boss" and d.depth==3)
end
do
    local _,p,r,l=setup()
    l:add(97,1,R.ROOM_TREASURE,true)
    l:add(71,2,R.ROOM_BOSS)
    r:door(3,97,R.ROOM_TREASURE,false)
    r:door(1,71,R.ROOM_BOSS,false)
    local route=Route.new(l)
    l.index=97 route:enter(l)
    l.index=84 route:enter(l)
    local s={p={x=320,y=400},build=Build.read(p),stage=3,time=55,clear=true,roomType=R.ROOM_DEFAULT}
    route:fail("d:0:1",s.time)
    check("Do not bounce back through a used side-room door during a cooldown",#route:choices(r,p,s,cfg)==0)
    s.time=130
    check("Recover the main door after cooldown without a round trip",route:choices(r,p,s,cfg)[1].dest==2)
end
do
    local ai,p,r,l=setup()
    bossDoor(r,l)
    local item=fakeEntity(E.ENTITY_PICKUP,160,280)
    item.Variant,item.SubType=K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_SACRED_HEART
    world.entities={item}
    check("Initially pick the free item",run(ai,4).action=="itemPickup")
    item.Price=15
    check("Drop a stale order the same tick an item becomes unaffordable",run(ai,1).action=="boss")
end
do
    local ai,p=setup()
    p.Position=Vector(329,297)
    local pedestal=fakeEntity(E.ENTITY_PICKUP,320,280)
    local coin=fakeEntity(E.ENTITY_PICKUP,240,280)
    pedestal.Variant,pedestal.SubType=K.PICKUP_COLLECTIBLE,0
    coin.Variant,coin.SubType=K.PICKUP_COIN,CoinSubType.COIN_PENNY
    world.entities={pedestal,coin}
    local arrived
    for t=1,44 do
        local c=run(ai,1)
        local x,y,v=p.Position.X,p.Position.Y,p.Velocity
        local mx,my=c.mx or 0,c.my or 0
        local k=0.98+0.155*(mx*v.X+my*v.Y)
        local vx,vy=v.X*0.62+mx*k,v.Y*0.62+my*k
        local u,w=x+v.X*1.456+vx*0.544,y+v.Y*1.456+vy*0.544
        if (u-320)^2+(w-280)^2<19^2 then vx,vy=0,0 else x,y=u,w end
        p.Position,p.Velocity=Vector(x,y),Vector(vx,vy)
        if (x-240)^2+(y-280)^2<21^2 then arrived=t break end
    end
    check("Walk past the empty pedestal instead of pushing against it",arrived and arrived<35)
end
