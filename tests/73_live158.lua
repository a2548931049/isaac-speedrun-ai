-- Check cues on the actual Sense -> Motion path. Every fixture starts
-- from a visible pose, no target room or future damage flag is supplied.
local E=EntityType
local Pilot=include("speedrun_ai.pilot")
local Arena=include("speedrun_ai.arena")
local cfg=include("speedrun_ai.config")
local function actor(t,v,x,y,anim,frame,tx,ty)
    local e=fakeEntity(t,x,y)
    e.Variant,e.Size,e.FrameCount,e.HitPoints=v,13,74,12
    e.TargetPosition=Vector(tx or 0,ty or 0)
    e.GetSprite=function(self) return self end
    e.GetAnimation=function() return anim end
    e.GetFrame=function() return frame end
    return e
end
local function observe(e,enabled)
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.time,world.paused=p,r,l,211,false
    r.clear,world.entities=false,{e}
    local ai=Pilot.new(setmetatable({attackWindows=enabled~=false},{__index=cfg}))
    ai:tick(Game(),p)
    for _,h in ipairs(ai.frame.hazards) do
        if h.hazard=="landing" and h.sourceId==e.InitSeed then return h,ai.frame end
    end
    return nil,ai.frame
end
do
    local e=actor(E.ENTITY_TICKING_SPIDER,0,180,320,"Jump",7,320,280)
    local h,s=observe(e)
    check("A visible target warns of a landing before takeoff",h and h.safeFor==9 and s.urgent)
    check("Leave room for post-landing momentum",h.pathX[12]>h.pathX[11])
    check("No jump cue if disabled",not observe(e,false))
    e=actor(E.ENTITY_TICKING_SPIDER,0,245,240,"Jump",12,310,280)
    e.EntityCollisionClass,e.Velocity=0,Vector(10,4)
    h,s=observe(e)
    check("A non-colliding airborne spider is not a solid body",#s.hazards==1 and h.safeFor==4)
    check("Use actual flight velocity",h.pathX[1]==255 and h.pathY[1]==244)
    check("Do not assume the previous jump after landing",
        not observe(actor(E.ENTITY_TICKING_SPIDER,0,290,270,"Idle",0,310,280)))
    check("Reject a missing target",not observe(actor(E.ENTITY_TICKING_SPIDER,0,245,240,"Jump",7)))
end
do
    local rag=actor(E.ENTITY_RAGLING,1,406,318,"Hop",5,200,280)
    rag.Velocity=Vector(-1.9,-0.4)
    local h=observe(rag)
    check("Ragling acceleration after the wind-up",h and math.abs(h.pathX[1]-397.46)<0.01)
    check("Do not give this model to a different variant",
        not observe(actor(E.ENTITY_RAGLING,0,406,318,"Hop",5,200,280)))
    local spider=actor(E.ENTITY_BIGSPIDER,0,320,214,"Idle",3,320,273)
    h=observe(spider)
    check("Big Spider can announce a run while stationary",h and h.pathY[5]>244)
    check("No extrapolated target when the run ends",
        not observe(actor(E.ENTITY_BIGSPIDER,0,320,214,"Idle",3)))
    local palm=actor(E.ENTITY_BIG_HORN,1,228,249,"HandSlap",17)
    palm.Size=20
    h=observe(palm)
    check("Hand warning reserves more than body contact",h and h.r>58 and h.safeFor==5)
    check("Only a slap has that reach",not observe(actor(E.ENTITY_BIG_HORN,1,228,249,"Idle",17)))
    palm.HasMortalDamage=function() return true end
    check("No new cue after a lethal tear",not observe(palm))
end
do
    local r=fakeRoom()
    check("Open rooms have no compulsory crossing",not next(Arena.new(r,false):crossings()))
    for j=3,6 do
        for _,i in ipairs({4,6}) do r:put(i,j,GridEntityType.GRID_PIT,GridCollisionClass.COLLISION_PIT) end
    end
    r:put(5,6,GridEntityType.GRID_PIT,GridCollisionClass.COLLISION_PIT)
    local a=Arena.new(r,false)
    local d=a:crossings()
    check("The entrance has a cost before the one-tile dead end",d[5+2*15]>0)
    check("Crossings cannot lie inside the pocket",d[5+5*15]>d[5+2*15])
    check("Reuse the computed map within one snapshot",a:crossings()==d)
    check("Pits are irrelevant in flight",not next(Arena.new(r,true):crossings()))
end
do
    local aim=include("speedrun_ai.aim")
    local f={targetable=true,clear=true,r=10,d=110,tx=210,ty=280,lead=11,hp=14,priority=1}
    local function fire(drift,immune)
        local s={attackWindows=true,p={x=320,y=280,vx=0,vy=drift,inv=0,fireDelay=0},
            build={kind="tears",shotSpeed=10,range=210,immune=immune,damage=3.5,charge=0,delay=5},
            tnt={{x=265,y=252,r=18}}}
        return aim.fire(s,nil,{held=0,dry=0},f)
    end
    check("A tear drifting into nearby TNT must wait",fire(-2.4,false)==0)
    check("A shot drifting away from TNT is allowed",fire(2.4,false)==-1)
    check("Explosive immunity keeps the shot",fire(-2.4,true)==-1)
end

do
    local function lane(x,y,flags,kind)
        local target=actor(kind or E.ENTITY_FATTY,0,440,280,"Walk",1)
        local rock=actor(E.ENTITY_STONEY,0,x,y,"Walk",1)
        rock.CollisionDamage,rock.EntityCollisionClass=0,EntityCollisionClass.ENTCOLL_PLAYEROBJECTS
        rock.IsVulnerableEnemy,rock.CanShutDoors=function() return false end,function() return false end
        local p,r=fakePlayer(),fakeRoom()
        p.TearFlags=flags or TearFlags.TEAR_NORMAL
        r.clear=false
        world.p,world.room,world.level,world.time,world.entities=p,r,fakeLevel(),125,{target,rock}
        local ai=Pilot.new(cfg)
        local cmd=ai:tick(Game(),p)
        check("Keep the stick within the unit circle",cmd.mx^2+cmd.my^2<=1.0001)
        return ai.frame.foes[1]
    end
    check("A Stoney between player and target affects the firing line",lane(380,280).guarded)
    check("A Stoney on the other side of the target is not a shield",not lane(480,280).guarded)
    check("An adjacent lane is still open",not lane(380,350).guarded)
    check("Piercing tears keep their original lane",not lane(380,280,TearFlags.TEAR_PIERCING).guarded)
    check("A flying ring is not a steady firing lane",not lane(380,280,nil,E.ENTITY_RING_OF_FLIES).guarded)
end

do
    local a,p,r=Pilot.new(cfg),fakePlayer(),fakeRoom()
    local pin=actor(E.ENTITY_PIN,2,210,280,"Attack3Charge",26)
    pin.IsBoss=function() return true end
    r.clear=false
    world.p,world.room,world.level,world.entities=p,r,fakeLevel(),{pin}
    local function warning(t)
        world.time=t
        a:tick(Game(),p)
        local rays={}
        for _,e in ipairs(a.frame.hazards) do
            if e.hazard=="beam" and e.sourceId==pin.InitSeed then rays[#rays+1]=e end
        end
        return rays
    end
    local first=warning(100)
    check("Keep only the charge line before any delay",#first==1 and first[1].dy==0)
    pin.GetAnimation=function() return "Attack3ShootRight" end
    pin.GetFrame=function() return 1 end
    p.Position=Vector(340,225)
    for t=101,105 do warning(t) end
    local delayed=warning(106)
    check("A delayed pulse can reacquire a changed bearing",#delayed==2 and delayed[1].dy<0 and delayed[2].dy==0)
    p.Position=Vector(350,350)
    check("Do not rotate the forecast to follow every step",warning(107)[1].dy==delayed[1].dy)
    pin.GetAnimation=function() return "Idle" end
    check("Both pulse warnings expire on interruption",#warning(108)==0)
end
