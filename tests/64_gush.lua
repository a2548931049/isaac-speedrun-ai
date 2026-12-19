local E,V=EntityType,EffectVariant
local Sense=include("speedrun_ai.sense")
local Build=include("speedrun_ai.build")
local Arena=include("speedrun_ai.arena")
local O=include("speedrun_ai.objectives")
local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
world.p,world.room,world.level,world.paused=p,r,l,false
p.Position,r.clear=Vector(190,370),false
local g=fakeEntity(E.ENTITY_GUSH,320,360)
local tar=fakeEntity(E.ENTITY_TARBOY,370,200)
g.CollisionDamage=0
local pool=fakeEntity(E.ENTITY_EFFECT,202,363)
pool.SpawnerType,pool.Variant,pool.Scale=0,V.CREEP_BLACK,1
pool.ToEffect=function(self) return self end
local function observe(entities,windows)
    world.entities=entities
    local s=Sense.read(Game(),r,p,Build.read(p),{attackWindows=windows})
    local a=Arena.new(r,p.CanFly)
    local costs=O.costs(s,a)
    return s,costs,a:index(202,363)
end
local s,cost,index=observe({pool,g},true)
check("Black creep is a terrain cost near a Gush",#s.slows==1 and cost.slow[index] and not cost[index] and not s.urgent)
s,cost=observe({g,pool,pool},true)
check("Do not add a per-patch contact penalty",#s.hazards==0 and not cost[index])
s=observe({pool,tar,g},true)
check("Tar Boys still make the surface hazardous",not s.slows and #s.avoid==1 and s.urgent)
s=observe({pool},true)
check("Keep unknown black effects conservative",not s.slows and #s.avoid==1)
pool.SpawnerType=E.ENTITY_GUSH
s=observe({pool},true)
check("Recognize the source after it disappears",#s.slows==1)
s=observe({g,pool},false)
check("Keep the opt-out",not s.slows and #s.avoid==1)
pool.Variant=V.CREEP_RED
s=observe({g,pool},true)
check("Red creep remains dangerous",not s.slows and s.urgent and #s.avoid==1)
pool.Variant=V.CREEP_BLACK
p.CanFly=true
s=observe({g,pool},true)
check("No slowdown applied to flying players",not s.slows and #s.avoid==0)
local sim=dofile(TEST_ROOT.."/bench/gush.lua")
for _,n in ipairs({1,6,17,28,33,47}) do
    local row=sim(n)
    check("Hit both stationary enemies in 1.1298 #"..n,row.hits==12 and row.clear and row.ticks<360)
end

-- MDCS 4Y7R. Waiting for a Cod Worm to open without firing is a
-- permanent loop. A dormant Host still requires its own bait behaviour.
local Pilot=include("speedrun_ai.pilot")
local function hidden(kind,enabled,blocked)
    local player,room=fakePlayer(),fakeRoom()
    local actor=fakeEntity(kind,320,280)
    actor.IsVulnerableEnemy=function() return false end
    actor.Size=14
    player.Position=Vector(192,280)
    if blocked then room:put(5,4,GridEntityType.GRID_ROCK,GridCollisionClass.COLLISION_SOLID) end
    function room:CheckLine() return true end
    local cfg={}
    for k,v in pairs(include("speedrun_ai.config")) do cfg[k]=v end
    cfg.attackWindows=enabled
    world.p,world.room,world.level,world.entities,world.paused=player,room,fakeLevel(),{actor},false
    room.clear=false
    local ai=Pilot.new(cfg)
    ai:tick(Game(),player)
    return ai.command,ai.mem
end
local cmd,mem=hidden(E.ENTITY_COD_WORM,true,false)
check("Stimulate a closed Cod Worm without claiming an exposed target",
    cmd.sx==1 and not cmd.target.targetable and mem.exposedDry==0)
check("Leave an ordinary Host alone",hidden(E.ENTITY_HOST,true,false).sx==0)
check("Do not claim a blocked line",hidden(E.ENTITY_COD_WORM,true,true).sx==0)
check("Opt out of activation shots",hidden(E.ENTITY_COD_WORM,false,false).sx==0)
local worm=dofile(TEST_ROOT.."/bench/worm.lua")
for _,n in ipairs({1,8,15,26,31,36}) do
    local row=worm(n)
    check("Require both activation and actual hits in 1.187 #"..n,row.opened and row.hits==4 and row.clear)
end
