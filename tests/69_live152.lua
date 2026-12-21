-- Reference coordinates come from the live Arena logs. Check the whole
-- sense -> forecast path independently of the synthetic volley generator.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local E=EntityType

local function scene(actors,windows,x,y,speed)
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    p.Position,p.MoveSpeed=Vector(x or 320,y or 280),speed or 1
    r.clear,r.kind=false,RoomType.ROOM_BOSS
    world.p,world.room,world.level,world.paused,world.entities=p,r,l,false,actors
    world.time=1000
    local ai=Pilot.new(setmetatable({attackWindows=windows~=false},{__index=cfg}))
    ai:tick(Game(),p)
    return ai.frame
end

do
    local room=fakeRoom()
    local p,l=fakePlayer(),fakeLevel()
    room.clear=false
    room:put(12,4,GridEntityType.GRID_ROCK,GridCollisionClass.COLLISION_SOLID)
    local e=fakeEntity(E.ENTITY_MULLIGAN,190,280)
    e.CollisionDamage,e.Variant,e.Size,e.Velocity=0,2,13,Vector(5,0)
    local ai=Pilot.new(cfg)
    world.p,world.room,world.level,world.entities,world.time=p,room,l,{e},1200
    ai:tick(Game(),p)
    check("No turning prediction before observing a turn",ai.frame.closingBurst and not ai.frame.burstTurn)
    e.Position,e.Velocity,world.time=Vector(195,280),Vector(5,1),1201
    local c=ai:tick(Game(),p)
    check("A change of bearing identifies a pursuing explosive",
        ai.frame.burstTurn and ai.frame.burstTurn.id==e.InitSeed and c.mx^2+c.my^2<=1.0001)
    world.time=1210
    ai:tick(Game(),p)
    check("Do not carry a stale approach through a pause",not ai.frame.burstTurn)
    e.InitSeed,world.time=e.InitSeed+1,1211
    ai:tick(Game(),p)
    check("Newly observed enemies keep their own motion history",not ai.frame.burstTurn)
end

do
    local function shot(flags,x,y,vx,vy,source,windows)
        local e=fakeEntity(E.ENTITY_PROJECTILE,x,y)
        e.ProjectileFlags,e.FrameCount,e.SpawnerType=flags,0,source or E.ENTITY_MEGA_MAW
        e.Velocity,e.Size=Vector(vx,vy),5
        e.HasProjectileFlags=function(self,bit) return self.ProjectileFlags & bit~=0 end
        return scene({e,fakeEntity(E.ENTITY_HORF,230,355)},windows).hazards[1]
    end
    local function reaches(h,x,y)
        return h.pathX and math.abs(h.pathX[5]-x)<0.001 and math.abs(h.pathY[5]-y)<0.001
    end
    check("Fast CCW FireRing",reaches(shot(12288,320,162.5,-12.110713,8.850459),348.609558,206.147644))
    check("Fast CW FireRing",reaches(shot(10240,320,162.5,-14.715366,-2.908263),327.50116,110.853531))
    check("Reverse large ring",reaches(shot(12416,320,280,-10.138688,2.730748),327.694214,315.712402))
    check("Both orbit bits identify the CCW inner ring",
        reaches(shot(14464,320.016296,280.107971,-7.3453,-0.2631),317.8023,305.5843))
    check("No forced orbit with a different launch speed",not shot(12288,320,280,8,0).pathX)
    check("No forced orbit for slowed shots",not shot(10240 | ProjectileFlags.SLOWED,320,280,15,0).pathX)
    check("Do not predict the same flags on a different spawner",not shot(12288,320,280,15,0,E.ENTITY_HORF).pathX)
    check("Respect disabled attack windows",not shot(12416,320,280,10.5,0,nil,false).pathX)
end

local function actor(kind,variant,anim,frame)
    local e=fakeEntity(kind,270,280)
    e.Variant,e.Size,e.HitPoints=variant,13,35
    e.TargetPosition,e.V1=Vector(0,0),Vector(0,0)
    e.ToNPC=function(self) return self end
    e.GetSprite=function()
        return {GetAnimation=function() return anim end,GetFrame=function() return frame end}
    end
    return e
end

do
    local e=actor(E.ENTITY_HOPPER,1,"Hop",1)
    e.Position,e.TargetPosition=Vector(280,440),Vector(480,680)
    local h=scene({e}).hazards[1]
    check("Windup advances slowly",h.sourceId==e.InitSeed and math.abs(h.pathX[3]-283.41226)<0.001)
    check("Long Hop: measured y after seven updates",math.abs(h.pathY[7]-504.99908)<0.001)
    check("Long Hop can travel farther than 24 per tick",
        (h.pathX[7]-h.pathX[6])^2+(h.pathY[7]-h.pathY[6])^2>24^2)
    e.Position,e.TargetPosition=Vector(280,240),Vector(320,280)
    h=scene({e}).hazards[1]
    check("Short hops do not snap to the landing cell",h.pathX[7]<305)
    check("Disabled predictions keep the body",not scene({e},false).hazards[1].pathX)
    local jump=actor(E.ENTITY_HOPPER,1,"Hop",7)
    jump.TargetPosition,jump.Velocity=Vector(410,280),Vector(10,0)
    check("Keep room for a launch deflection",scene({jump}).hazards[1].r==jump.Size+9)
    jump=actor(E.ENTITY_HOPPER,1,"Hop",8)
    jump.TargetPosition,jump.Velocity=Vector(410,280),Vector(7,-10)
    local deflected=scene({jump}).hazards[1]
    check("At Hop 8 use the measured change of bearing without a second buffer",
        deflected.r==jump.Size and math.abs(deflected.pathY[1]-273)<0.001)
end

do
    local f=actor(E.ENTITY_POLYCEPHALUS,0,"Dirt",1)
    f.EntityCollisionClass,f.Velocity=0,Vector(3.5,0)
    local s=scene({f})
    check("Moving dirt signals emergence before collision is enabled",
        not s.foes[1].collides and s.urgent and #s.hazards==1 and s.hazards[1].hazard=="landing")
    check("No emergence forecast with cues disabled",#scene({f},false).hazards==0)
    f.EntityCollisionClass=4
    check("Never duplicate the emerged body",#scene({f}).hazards==1 and scene({f}).hazards[1].hazard=="body")
    local g=actor(E.ENTITY_GURGLING,1,"ChargeUp",1)
    g.V1=Vector(1.95,0)
    local body=scene({g}).foes[1]
    check("Gurgling heading can lead the sprite by a frame",
        body.pathX and math.abs(body.pathX[1]-271.95)<0.001 and body.pathY[1]==280)
    g.V1=Vector(1.3,0)
    local slow=scene({g}).foes[1]
    check("Keep the slower Gurgling on its existing measured path",
        not slow.rushX and slow.pathX and math.abs(slow.pathX[1]-271.3)<0.001)
end

do
    local p=actor(E.ENTITY_POOTER,0,"Attack",5)
    p.CollisionDamage=0
    local s=scene({p})
    check("Harmless body still has a close projectile windup",s.preparing and #s.hazards==0)
    check("Stop warning at actual release",not scene({actor(E.ENTITY_POOTER,0,"Attack",7)}).preparing)
    local ghost=actor(E.ENTITY_THE_HAUNT,10,"Shoot",5)
    check("The small ghost also needs muzzle clearance",scene({ghost}).preparing)
    check("The parent uses a different attack",not scene({actor(E.ENTITY_THE_HAUNT,0,"Shoot",5)}).preparing)
    local d=actor(E.ENTITY_DINGLE,1,"Whistle",17)
    check("Reserve space for Dips as soon as the whistle starts",scene({d}).whistle)
    check("Return control to actual Dips",not scene({actor(E.ENTITY_DINGLE,1,"Whistle",18)}).whistle)
    check("Whistle respects attackWindows",not scene({d},false).whistle)
    local shot=scene({p},true,320,280,0.8)
    check("Slow builds reserve both an exit and space for a Pooter shot",
        shot.spit and #shot.preparing==2 and not shot.preparing[1].spread)
    check("Faster builds do not lose their shooting lane",#s.preparing==1)
    local slide=actor(E.ENTITY_DINGLE,1,"Slide",10)
    slide.Position,slide.Size,slide.Velocity=Vector(470,162),20,Vector(-10.5,1.4)
    local edge=scene({slide},true,325,175)
    check("A measured slide along the top wall keeps a downward exit",
        edge.slideThreat and edge.preparing and edge.preparing[1].side==1)
    slide.Position=Vector(470,280)
    check("No forced side in the open",not scene({slide}).preparing)
    slide.Position,slide.Velocity=Vector(470,162),Vector(12,0)
    check("Release the warning once the slide is moving away",not scene({slide},true,325,175).slideThreat)
end

do
    local h=actor(E.ENTITY_HOPPER,0,"Hop",4)
    h.TargetPosition=Vector(320,280)
    local f=actor(E.ENTITY_FATTY,0,"AttackHori",21)
    f.Position,f.InitSeed=Vector(244,365),451
    local warned=scene({f,h})
    check("Hopper plus imminent Fatty push uses the live approach point",
        warned.push and warned.push.pushIn==1 and warned.hopping and warned.foes[2].hopMark==320)
    check("Do not force a second push after frame 22",scene({actor(E.ENTITY_FATTY,0,"AttackVert",22)}).push.pushIn==0)
    check("Clear the pulse forecast after recovery",not scene({actor(E.ENTITY_FATTY,0,"AttackVert",26)}).push)
    check("Only use observed Fatty attacks",not scene({actor(E.ENTITY_FATTY,0,"WalkVert",17)}).push)
    check("Puff response respects attackWindows",not scene({f,h},false).push)
    local rider=actor(E.ENTITY_FAMINE,0,"AttackDashStart",20)
    rider.Size,rider.Position,rider.Velocity=25,Vector(250,355),Vector(-1,0.75)
    local windup=scene({rider},true,420,365,0.8)
    check("Anticipate the narrow side closing during the Famine windup",
        windup.preparing and windup.preparing[1].side==1 and windup.riderAim==0.8)
    rider.Position=Vector(100,280)
    check("Long lead in open space keeps a firing window",not scene({rider},true,465,280).riderAim)
end

do
    local Arena=include("speedrun_ai.arena")
    local room=fakeRoom()
    for y=3,6 do
        for _,x in ipairs({4,6}) do
            room:put(x,y,GridEntityType.GRID_PIT,GridCollisionClass.COLLISION_PIT)
        end
    end
    local function depths(fly) return Arena.new(room,fly):blindLanes() end
    check("An open corridor is not a dead end",not depths(false)[5+4*15])
    room:put(5,6,GridEntityType.GRID_PIT,GridCollisionClass.COLLISION_PIT)
    local lanes=depths(false)
    check("Blind lane measured from the first junction",lanes[5+3*15]==1 and lanes[5+5*15]==3)
    check("Pits do not block a flying player",not depths(true)[5+5*15])
end
