-- Fast regression sentinels. The complete phase sweep lives in audit --suite cycle.
local spikes=dofile(TEST_ROOT.."/bench/spikes.lua")
for _,speed in ipairs({0.65,1,1.3,2}) do
    local ticks,contact,turns=spikes(speed,0,false,true)
    check("Safe alternative lane on the return trip at "..speed,
        ticks>0 and ticks<=300 and not contact and turns==0)
end

local budget=dofile(TEST_ROOT.."/bench/budget.lua")
for seed=1,24 do
    local r=budget(seed)
    check("Extra keys must not block the one-rock route #"..seed,
        r.clear and r.keysSpent<=r.variant and (r.variant==2 or r.keysSpent==0 and r.bombsSpent==1))
end

-- Both paths reach a common corridor before a mandatory lock. The cheapest
-- arrival already used a key. Preserve the alternative that saved it.
local Arena=include("speedrun_ai.arena")
local room,pass=fakeRoom(),{}
for _,col in ipairs({5,10}) do
    for row=1,7 do room:put(col,row,GridEntityType.GRID_PIT,GridCollisionClass.COLLISION_PIT) end
    room:put(col,4,GridEntityType.GRID_LOCK,GridCollisionClass.COLLISION_SOLID)
    pass[col+60]={kind="unlock",cost=8}
end
room:put(5,2,GridEntityType.GRID_ROCK,GridCollisionClass.COLLISION_SOLID)
pass[35]={kind="bomb",cost=21}
local a=Arena.new(room,false)
local first,stand,k,b=a:affordable(62,72,{},pass,1,1)
check("Keep a key across the merge",first==pass[35] and stand.i==34 and k==1 and b==1)
check("Stop when neither branch is affordable",not a:affordable(62,72,{},pass,1,0))

local bench=dofile(TEST_ROOT.."/bench/scenes.lua")
for _,seed in ipairs({177,181,193,209,232,235,240,264,296}) do
    local row=bench("spike-lab",seed)
    check("Safe transformed wave #"..seed,row.clear and row.damage==0 and row.ticks<300)
end
local early,late=bench("lanes",13),bench("lanes",19)
check("A short detour beats a long wait",early.lane~=280 and early.ticks<95 and early.damage==0)
check("Use the direct gate when open",late.lane==280 and late.wait==0 and late.damage==0)
local braking=bench("lanes",47)
check("Account for braking already completed",braking.lane==280 and braking.ticks<=45 and braking.damage==0)

do
    local Pilot=include("speedrun_ai.pilot")
    local cfg=include("speedrun_ai.config")
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.entities=p,r,l,{}
    p.Position,p.bombs=Vector(280,280),0
    l:add(85,1,RoomType.ROOM_BOSS)
    r:door(2,85,RoomType.ROOM_BOSS,false)
    for y=2,7 do r:put(7,y,GridEntityType.GRID_PIT,GridCollisionClass.COLLISION_PIT) end
    r:put(7,4,GridEntityType.GRID_SPIKES_ONOFF,0,1)
    local spike=r.grids[67]
    spike.ToSpikes=function(self) return self end
    local function plan(state)
        local ai=Pilot.new(cfg)
        spike.State,spike.Timeout=state,55
        for t=1,4 do world.time=t ai:tick(Game(),p) end
        return ai.command.action
    end
    check("Take an open shortcut instead of the long dry route",plan(1)=="cross")
    check("Prefer the dry route over a long wait",plan(0)=="boss")
    p.red=1
    check("Keep the dry route at low health",plan(1)=="boss")
end

do
    local Pilot=include("speedrun_ai.pilot")
    local cfg=include("speedrun_ai.config")
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.entities=p,r,l,{}
    p.Position,p.keys,p.bombs=Vector(120,280),2,0
    l:add(85,1,RoomType.ROOM_TREASURE)
    r:door(2,85,RoomType.ROOM_TREASURE,true)
    r.doors[2].GetVariant=function() return DoorVariant.DOOR_LOCKED_DOUBLE end
    for row=1,7 do r:put(7,row,GridEntityType.GRID_PIT,GridCollisionClass.COLLISION_PIT) end
    r:put(7,4,GridEntityType.GRID_LOCK,GridCollisionClass.COLLISION_SOLID)
    local function plan()
        local ai=Pilot.new(cfg)
        for t=1,5 do world.time=t ai:tick(Game(),p) end
        return ai.command.action
    end
    check("Reserve two keys at a double door",plan()~="unlock")
    p.keys=3
    check("An extra key opens the approach",plan()=="unlock")
end

do
    local Crossing=include("speedrun_ai.crossing")
    local Patrol=include("speedrun_ai.patrol")
    local r=fakeRoom()
    r:put(7,4,GridEntityType.GRID_SPIKES_ONOFF,0,1)
    local spike=r.grids[67]
    spike.ToSpikes=function(self) return self end
    spike.Timeout=55
    local s={p={x=280,y=280,r=10,vx=0,vy=0},time=1,build={moveSpeed=8.7},patrols={}}
    local grid=Arena.new(r,false)
    local direct=Crossing.edges(s,grid,r,{}, {})[66][1]
    check("Free timed edge can depart now",direct.wait==0)
    local h={x=320,y=280,r=16,pathX={},pathY={}}
    for i=1,32 do h.pathX[i],h.pathY[i]=320,280+math.max(0,i-12)*7 end
    s.patrols={h}
    local delayed=Crossing.edges(s,grid,r,{}, {})[66][1]
    check("Wait for a moving block to leave the open lane",delayed.wait>0 and delayed.wait<32)
    check("Check collisions in between samples",Patrol.gap2(h,1,310,305,330,305)==625)
    -- The combined search must pay the lock beyond a timed cut.
    for y=1,7 do
        if y~=4 then
            for _,x in ipairs({7,10}) do r:put(x,y,GridEntityType.GRID_PIT,GridCollisionClass.COLLISION_PIT) end
        end
    end
    r:put(10,4,GridEntityType.GRID_LOCK,GridCollisionClass.COLLISION_SOLID)
    grid=Arena.new(r,false)
    local lanes=Crossing.edges(s,grid,r,{}, {})
    local locks={[70]={kind="unlock",cost=8}}
    check("Do not cross toward an unaffordable lock",not grid:affordable(66,72,{},locks,0,0,lanes))
    local op,_,spent=grid:affordable(66,72,{},locks,1,0,lanes)
    check("Plan the full mixed route before crossing",op and op.kind=="cross" and spent==1)
end
