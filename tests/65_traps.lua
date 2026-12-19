-- Position-only fixture from the grid log of the blocked plate room.
local G=GridEntityType
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local function setup(from,shots)
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.level,world.room,world.entities,world.time=p,l,r,{},0
    r.clear=false
    p.Position=Vector(from,280)
    p.bombs=shots or 1
    for j=1,13 do if j~=9 then r:put(j,1,G.GRID_ROCK,3) end end
    r:put(9,1,G.GRID_PRESSURE_PLATE,0)
    for i=2,12,2 do r:put(i,2,G.GRID_TNT,2) end
    for i=2,12,2 do r:put(i,6,G.GRID_TNT,2) end
    r:put(9,3,G.GRID_TNT,2)
    r:put(9,5,G.GRID_TNT,2)
    for _,i in ipairs({31,43,46,58}) do r:put(i%15,math.floor(i/15),G.GRID_ROCK,3) end
    return Pilot.new(cfg),p,r
end

for _,from in ipairs({80,320,560}) do
    local ai,p,r=setup(from,0)
    for t=1,5 do world.time=t ai:tick(Game(),p) end
    local g=ai.mem.goal
    check("Find a firing lane with no bombs from "..from,g and g.action=="chain" and g.exit)
    check("Retreat fits in the tear's flight time "..from,
        ((g.x-g.exit.x)^2+(g.y-g.exit.y)^2)<((g.flight-5)*ai.build.moveSpeed)^2)
    for _,obj in ipairs(g.chain) do
        assert((g.exit.x-obj.x)^2+(g.exit.y-obj.y)^2>91^2,"Unsafe stopping position in the chain")
    end
    p.Position,p.Velocity=Vector(g.x,g.y),Vector(0,0)
    world.time=6
    local c=ai:tick(Game(),p)
    check("Fire a tear and prepare a retreat "..from,not c.use and
        (math.abs(c.sx or 0)+math.abs(c.sy or 0))>0 and ai.mem.escape)
    world.time=7
    local move=ai:tick(Game(),p)
    check("Retreat on the tick following release "..from,move.action=="escape" and not move.use)
end
do
    local ai,p=setup(320)
    p.weapon=WeaponType.WEAPON_SPIRIT_SWORD
    for t=1,5 do world.time=t ai:tick(Game(),p) end
    check("Find a timed retreat for a short-range loadout",ai.mem.goal and ai.mem.goal.type=="bomb" and ai.mem.goal.escape)
end

-- Re-evaluate a committed shot if its plate has already been pressed,
-- the line is obstructed or the selected barrel is no longer eligible.
do
    local Blast=include("speedrun_ai.blast")
    local ai,p,r=setup(320,0)
    for t=1,5 do world.time=t ai:tick(Game(),p) end
    local g,s,a=ai.mem.goal,ai.frame,ai.arena
    local tree=a:flood(p.Position.X,p.Position.Y,{})
    local function retry()
        return Blast.firingSquare(s,a,tree,ai.mem,a.cells[g.entry],g)
    end
    check("Current gallery shot remains valid",retry().barrel.i==g.barrel)
    ai.mem.ignore[g.key]=s.time+30
    check("Never lock on an ignored barrel",not retry())
    ai.mem.ignore[g.key]=nil
    tree.cost[a:index(g.x,g.y)]=1000
    check("Occupied firing square invalidates the plan",not retry())
    tree.cost[a:index(g.x,g.y)]=nil
    a.cells[a:index((g.x+g.rockX)/2,(g.y+g.rockY)/2)].shot=true
    check("Blocked line invalidates the plan",not retry())
    r.grids[24].State=3
    world.time=20
    ai:tick(Game(),p)
    check("Cleared plate releases the gallery plan",not ai.mem.goal or not ai.mem.goal.barrel)
end

local gallery=dofile(TEST_ROOT.."/bench/gallery.lua")
for _,seed in ipairs({1,2,3,4,5,8,10,13,17,24,25,29,33,34,40,48,57,64}) do
    local r=gallery(seed)
    check("Finish FXSY plate without oscillating "..seed,r.clear and r.switches==0 and
        not r.spent and r.hits>=2 and r.damage==0 and r.first<48)
end

do
    local ai,p=setup(320,0)
    local recorder=include("speedrun_ai.recorder")
    recorder.start()
    ai:tick(Game(),p)
    table.insert(ai.frame.hazards,{hazard="landing",x=222.5,y=244.7,safeFor=3.125})
    recorder.tick(Game(),p,ai)
    check("Fractional warning time must not disable the recorder",world.log:find("Trace t0 ",1,true)~=nil)
end
do
    local ai,p,r=setup(320)
    r.grids={}
    local hand=fakeEntity(EntityType.ENTITY_MOMS_HAND,320,240)
    p.Position=Vector(320,240)
    hand.TargetPosition,hand.EntityCollisionClass=Vector(0,0),0
    hand.IsActiveEnemy=function() return false end
    local frame=0
    hand.GetSprite=function() return {GetAnimation=function() return "JumpDown" end,GetFrame=function() return frame end} end
    world.entities={hand}
    ai:tick(Game(),p)
    check("Do not dodge a hand while it is still tracking",not ai.frame.urgent)
    for t=1,12 do
        frame,world.time=t,t
        local c=ai:tick(Game(),p)
        local v=p.Velocity
        local mx,my=c.mx or 0,c.my or 0
        local vx,vy=v.X*0.775+0.98*mx,v.Y*0.775+0.98*my
        p.Position=Vector(p.Position.X+1.456*v.X+0.544*vx,p.Position.Y+1.456*v.Y+0.544*vy)
        p.Velocity=Vector(vx,vy)
    end
    check("Escape the hand despite an empty target vector",(p.Position.X-320)^2+(p.Position.Y-240)^2>42^2)
end
do
    local Crossing=include("speedrun_ai.crossing")
    local Arena=include("speedrun_ai.arena")
    local r=fakeRoom()
    r:put(4,4,GridEntityType.GRID_SPIKES_ONOFF,0,1)
    local spike=r.grids[64]
    spike.ToSpikes=function(self) return self end
    spike.Timeout=25
    local m,s={}, {time=0,clear=true}
    local a=Arena.new(r,false)
    local function observe(change)
        s.time=s.time+1
        if change then spike.Timeout=spike.Timeout-1 end
        Crossing.observeClear(s,a,r,m)
        return a.cells[64].spikes
    end
    for i=1,5 do observe() end
    check("No plate means no inference from stopped timers",observe())
    r:put(5,4,GridEntityType.GRID_PRESSURE_PLATE,0,3)
    a=Arena.new(r,false)
    for i=1,5 do observe(true) end
    check("A cleared room with running spikes is still hazardous",observe(true))
    check("A single unchanged timeout is insufficient",observe())
    check("Three matching values after activation release the return path",not observe())
    check("A restarted timer immediately closes the route",observe(true))
    spike.State=0
    for i=1,5 do observe() end
    check("Never release raised spikes",observe())
end

do
    local bends=dofile(TEST_ROOT.."/bench/bends.lua")
    for _,seed in ipairs({1,12,53,115,144,192}) do
        local result=bends(seed)
        check("Staggered corner and return "..seed,result.plate and result.clear and result.damage==0)
    end
end
