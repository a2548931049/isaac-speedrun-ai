local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local E=EntityType
local function scene(t)
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    local e=fakeEntity(t,320,280)
    world.p,world.room,world.level,world.entities,world.paused=p,r,l,{e},false
    r.clear,p.Position=false,Vector(320,380)
    e.ToNPC,e.GetSprite,e.ToEffect=function(self) return self end,function(self) return self end,function(self) return self end
    e.GetAnimation=function(self) return self.anim end
    e.GetFrame=function(self) return self.frame end
    e.TargetPosition=Vector(0,0)
    local function step(anim,frame)
        e.anim,e.frame=anim,frame
        local ai=Pilot.new(cfg)
        world.time=world.time+1
        ai:tick(Game(),p)
        local hazards={}
        for _,h in ipairs(ai.frame.hazards) do
            hazards[h.hazard]=hazards[h.hazard] or {}
            table.insert(hazards[h.hazard],h)
        end
        return hazards,ai.frame
    end
    return e,step
end

local b,step=scene(E.ENTITY_PEEP)
b.Variant,b.SubType,b.Size=1,1,27
local rays=step("AttackAlt01",1).beam
check("Both vertical rays commit before t11",#rays==2 and rays[1].safeFor==9 and rays[2].dy>0)
check("Eyes are offset from the body",rays[1].x==305 and rays[2].x==335 and rays[2].y==240)
rays=step("AttackAlt02",10).beam
check("Side rays point away from the body",rays[1].dx<0 and rays[2].dx>0 and rays[1].safeFor==0)
check("Observed beams take over at frame 11",not step("AttackAlt01",11).beam)
check("Do not fabricate beams for the pool attack",not step("Attack02",20).beam)
local _,s=step("Attack02",20)
check("Reserve splash space before the first pool",s.bloat.splash)
b.Velocity,b.EntityCollisionClass=Vector(-3,0),0
local air=step("JumpDown",19).landing[1]
check("Zero TargetPosition still projects the landing",air.x==290 and air.y==280 and air.safeFor==8)
check("Landing warning ends at collision",not step("JumpDown",29).landing)
b.Variant,b.EntityCollisionClass=0,4
check("Peep has no Bloat laser",not step("AttackAlt01",4).beam)
b.Variant,b.SubType=1,2
check("Unknown subtypes keep ordinary detection",not step("AttackAlt01",4).beam)
b.SubType,cfg.attackWindows=0,false
check("Bloat rollback",not step("AttackAlt01",4).beam)
cfg.attackWindows=true

local pool,read=scene(E.ENTITY_EFFECT)
pool.Variant,pool.SpawnerType,pool.SpawnerVariant=EffectVariant.CREEP_GREEN,E.ENTITY_PEEP,1
pool.FrameCount,pool.Scale,pool.Size=0,1,1
check("Allow for first-tick creep expansion",read().pool[1].r==40)
pool.Size=52
check("Do not shrink a measured pool",read().pool[1].r==52)
world.p.CanFly=true
check("Flying ignores creep",not read().pool)
world.p.CanFly,pool.SpawnerType=false,E.ENTITY_PLAYER
check("Do not dodge friendly creep",not read().pool)

local e,roll=scene(E.ENTITY_GUTS)
local r=world.room
for row=3,5 do r:put(3,row,GridEntityType.GRID_PIT,GridCollisionClass.COLLISION_PIT) end
world.p.Position=Vector(80,280)
e.Position,e.Velocity=Vector(183.8,200),Vector(7.5,0)
e.I1,e.I2,e.TargetPosition=1,0,Vector(200,200)
local _,s=roll("Roll",6)
local f=s.foes[1]
check("Forecast a corner, not a tangent",f.rollPath and math.abs(f.pathX[12]-200)<2 and math.abs(f.pathY[12]-263.8)<5)
check("Aim and contact use the same orbit",f.tx<205 and f.ty>225 and s.hazards[1].pathY==f.pathY)
e.Position,e.Velocity=Vector(195.8,200),Vector(4.5,0)
e.I1,e.I2,e.TargetPosition=0,1,Vector(0,0)
_,s=roll("Roll",7)
check("Braking carries the next direction",s.foes[1].pathY[4]>218)
e.I2=0
_,s=roll("Roll",8)
check("No marker outside a turn falls back",not s.foes[1].pathX)
e.TargetPosition=Vector(200,240)
cfg.attackWindows=false
_,s=roll("Roll",9)
check("Roll rollback",not s.foes[1].pathX)
cfg.attackWindows=true
e.Variant=1
_,s=roll("Roll",9)
check("Other variants keep ordinary aim",not s.foes[1].pathX)

-- BM06 YDL4 t9287..9314. After tracking the player for over five
-- seconds the shadow freezes. The old flank brought Isaac back to it.
local hand=scene(E.ENTITY_MOMS_DEAD_HAND)
hand.EntityCollisionClass=0
hand.Position=Vector(389,409)
world.p.Position=Vector(389,408)
local ai=Pilot.new(cfg)
local function tick(t)
    world.time=t
    -- The fixture supplies fixed positions, so do not trigger unpinning.
    ai.mem.mx,ai.mem.my=0,0
    return ai:tick(Game(),world.p)
end
for i=1,170 do tick(i) end
check("A following shadow does not invent a failed shot",ai.mem.dry==169 and ai.mem.exposedDry==0
    and not ai.mem.badLane and #ai.frame.hazards==0)
world.p.Position=Vector(475,401)
local c=tick(171)
check("No flank back into the locked hand",c.action~="flank" and ai.frame.hazards[1].hazard=="landing")
hand.EntityCollisionClass=4
tick(172)
check("Only attackable time counts toward changing lanes",ai.mem.exposedDry==1)
tick(173)
hand.HitPoints=5
tick(174)
check("Observed damage resets both clocks",ai.mem.dry==0 and ai.mem.exposedDry==0)

-- Clear line, nominally in range. A stalled long shot is a reason to
-- advance, but the old waypoint must not survive a jump across the room.
local lump=scene(E.ENTITY_LUMP)
world.p.Position,world.p.TearRange=Vector(80,360),600
lump.Position,lump.HitPoints=Vector(520,360),0.8
ai=Pilot.new(cfg)
for t=1,42 do tick(t) end
check("Allow time for a distant shot to arrive",not ai.command.target.engageRange)
for t=43,51 do tick(t) end
check("Approach after repeated unproductive shots",ai.command.target.engageRange==210 and ai.command.mx>0
    and ai.mem.firingPoint and ai.mem.firingPoint.x>200)
local old=ai.mem.firingPoint
lump.Position=Vector(80,200)
tick(52)
check("A teleport discards the old route and range limit",ai.command.target.relocated and ai.mem.stale==0
    and not ai.command.target.engageRange and ai.mem.firingPoint~=old)

-- 88KX 3KMA t706..721, green Bloat. The shot crossed z=0 near
-- (58.5,306.4), then dealt explosion damage at (101,356).
local shot,observe=scene(E.ENTITY_PROJECTILE)
shot.SpawnerType,shot.SpawnerVariant=E.ENTITY_PEEP,1
shot.ProjectileFlags=ProjectileFlags.EXPLODE
shot.HasProjectileFlags=function(self,flag) return self.ProjectileFlags==flag end
shot.Position,shot.Velocity=Vector(135.6,267.5),Vector(-5.5,2.8)
shot.Height,shot.FallingSpeed,shot.FallingAccel=-116.349,5.887,1.02
world.p.Position=Vector(101,356)
local impact=observe().landing[1]
check("A falling shot reserves the impact, not just its trajectory",math.abs(impact.x-58.5)<1
    and math.abs(impact.y-306.4)<1 and impact.safeFor==11 and impact.expires==17)
shot.SpawnerVariant=0
check("Ordinary explosive arcs reserve a landing too",observe().landing[1].r>=80)
shot.ProjectileFlags=0
check("An ordinary non-explosive arc does not invent a blast",not observe().landing)
shot.ProjectileFlags=ProjectileFlags.EXPLODE
shot.SpawnerVariant,shot.Height=1,nil
check("Missing arc data keeps the shot hazard",observe().shot and not observe().landing)
shot.Height=-116.349
world.p.items[CollectibleType.COLLECTIBLE_HOST_HAT]=true
check("Explosion immunity skips the impact reservation",not observe().landing)

local laser,readBeam=scene(E.ENTITY_LASER)
laser.SpawnerType,laser.SpawnerVariant,laser.Variant=E.ENTITY_PEEP,1,1
laser.PositionOffset,laser.AngleDegrees=Vector(0,-35),180
laser.ToLaser=function(self) return self end
laser.IsCircleLaser=function() return false end
laser.GetEndPoint=function() return Vector(40,245) end
check("The Bloat visual offset does not tilt its horizontal beam",readBeam().beam[1].dy==0)
laser.AngleDegrees=175
check("An oblique ray keeps its observed slope",readBeam().beam[1].dy==-35)

-- Fast corner, 0EEL 13BZ. A fresh NPC or a missed update must not
-- inherit the previous roller's speed estimate.
local fast=scene(E.ENTITY_GUTS)
for row=3,5 do world.room:put(5,row,GridEntityType.GRID_PIT,GridCollisionClass.COLLISION_PIT) end
fast.anim,fast.I1,fast.I2,fast.TargetPosition="Roll",2,0,Vector(200,240)
fast.Position,fast.Velocity=Vector(200,276.4),Vector(0,-10.4)
ai=Pilot.new(cfg)
tick(502)
check("A single fast sample could be knockback",not ai.command.target.rollPath)
fast.Position,fast.Velocity=Vector(200,265.9),Vector(0,-10.5)
tick(503)
local path=ai.command.target
check("Fast corner forecasts the new firing lane",path.fastRoll and math.abs(path.pathX[12]-233.5)<3
    and math.abs(path.pathY[12]-200.3)<3)
fast.Position=Vector(200,244.8)
tick(505)
check("Drop the fast estimate after a gap",not ai.command.target.fastRoll)

local corner=dofile(TEST_ROOT.."/bench/splash.lua")
for i=1,4 do
    check("Escape a wall-side splash with and without a charger "..i,corner(i).damage==0)
end

local boss,charge=scene(E.ENTITY_BUMBINO)
boss.Size,boss.V1=30,Vector(31.9,-70.8)
local rush=charge("UpCharge",1).landing[1]
check("UpCharge commits vertically before launch",rush.safeFor==11 and rush.pathX[14]==320
    and rush.pathY[11]==280 and rush.pathY[14]==214)
check("Use actual velocity on launch",not charge("UpCharge",13).landing)
boss.V1=nil
check("Missing charge axis does not fabricate a path",not charge("UpCharge",5).landing)
check("Swipe can reach before contact",charge("Swipe",9).landing[1].r>=147)
check("Ground slam covers the close lane",charge("GroundSlam",24).landing[1].safeFor==0)
check("Dizzy leaves an attack window",not charge("Dizzy",4).landing)
local bench=dofile(TEST_ROOT.."/bench/scenes.lua")
for _,i in ipairs({1,2,5,8}) do
    local row=bench("alcove",i)
    check("Find a route around the two covered Horfs "..i,row.clear and row.damage==0 and row.hits==6)
end
