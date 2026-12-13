local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local function setup(immune)
    local ai,p,r,l=Pilot.new(cfg),fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.time=p,r,l,0
    p.Position,p.weapon=Vector(480,400),WeaponType.WEAPON_TECH_X
    if immune then p.items[CollectibleType.COLLECTIBLE_PYROMANIAC]=true end
    r.clear=false
    r:put(10,6,GridEntityType.GRID_TNT,GridCollisionClass.COLLISION_OBJECT)
    world.entities={fakeEntity(EntityType.ENTITY_GURGLE,320,400)}
    ai:tick(Game(),p)
    ai.mem.held=ai.build.charge
    world.time=1
    return ai,p
end
local ai,p=setup(false)
local c=ai:tick(Game(),p)
check("Hold Tech X instead of triggering nearby fixed TNT with the edge of a ring",c.sx==-1 and ai.mem.held>ai.build.charge)
p.Position=Vector(560,400)
world.time=2
c=ai:tick(Game(),p)
check("Release the charge from outside the blast radius",c.sx==0 and c.sy==0 and ai.mem.held==0)
ai,p=setup(true)
c=ai:tick(Game(),p)
check("Static TNT does not delay a protected shot",c.sx==0 and ai.mem.held==0)

do
    local hero=fakePlayer()
    world.p,world.level,world.room=hero,fakeLevel(),fakeRoom()
    world.room.clear=false
    hero.items[CollectibleType.COLLECTIBLE_FIRE_MIND]=true
    world.entities={fakeEntity(EntityType.ENTITY_ATTACKFLY,365,280)}
    local function shoot(inv)
        hero.GetDamageCooldown=function() return inv end
        return Pilot.new(cfg):tick(Game(),hero).sx
    end
    check("Hold a close Fire Mind shot when vulnerable",shoot(0)==0)
    check("Use a long damage cooldown to fight a close attacker",shoot(22)==1)
    check("Do not rely on an expiring cooldown",shoot(3)==0)
    hero.items[CollectibleType.COLLECTIBLE_IPECAC]=true
    check("A second source of self damage keeps the distance rule",shoot(22)==0)
end
do
    local p=fakePlayer()
    world.p,world.level,world.room=p,fakeLevel(),fakeRoom()
    local bomb=fakeEntity(EntityType.ENTITY_BOMB,420,280)
    bomb.Variant,bomb.FrameCount,bomb.RadiusMultiplier=BombVariant.BOMB_SUPERTROLL,12,1
    bomb.ToBomb=function(self) return self end
    world.entities={bomb}
    world.room.clear=false
    world.room:put(10,4,GridEntityType.GRID_PRESSURE_PLATE,0)
    local pilot=Pilot.new(cfg)
    world.time=100
    local escape=pilot:tick(Game(),p)
    world.entities={}
    world.time=190
    local resumed=pilot:tick(Game(),p)
    check("Avoid a pursuing bomb without blacklisting the plate",
        escape.action=="escape" and resumed.action=="plate" and not next(pilot.mem.ignore))
end
