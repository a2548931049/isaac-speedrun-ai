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
