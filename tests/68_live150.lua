-- Short sensor and policy probes from the 1.1.49 damage windows.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local E=EntityType
local function scene(entities,enabled)
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    r.clear=false
    p.Position=Vector(320,280)
    world.p,world.room,world.level,world.paused,world.entities=p,r,l,false,entities
    world.time=1000
    local options=setmetatable({attackWindows=enabled~=false},{__index=cfg})
    local pilot=Pilot.new(options)
    pilot:tick(Game(),p)
    return pilot.frame
end
local function actor(kind,variant,anim,frame)
    local e=fakeEntity(kind,320,180)
    e.Variant,e.Size,e.HitPoints=variant,13,150
    e.IsBoss=function() return true end
    e.TargetPosition,e.V1=Vector(0,0),Vector(0,0)
    e.ToNPC=function(self) return self end
    e.GetSprite=function()
        return {GetAnimation=function() return anim end,GetFrame=function() return frame end}
    end
    return e
end

do
    local f=actor(E.ENTITY_FAMINE,0,"AttackDashStart",28)
    f.Position,f.Velocity,f.Size=Vector(180,280),Vector(14,1),25
    local s=scene({f})
    check("Retain a lateral exit after Famine starts moving",s.preparing and s.chargeThreat)
    f.Velocity=Vector(-14,1)
    check("Release a receding rider",not scene({f}).preparing)
    f.Velocity=Vector(14,1)
    check("Rider respects attackWindows",not scene({f},false).preparing)
    local d=actor(E.ENTITY_DINGLE,1,"Slide",2)
    check("Predict a second Dangle slide",scene({d}).preparing)
    check("Keep the last Dangle cue on a delayed release",scene({actor(E.ENTITY_DINGLE,1,"Slide",6)}).preparing)
    d.Velocity=Vector(0,14)
    check("Moving Dangle resumes the measured dash",not scene({d}).preparing)
end

do
    local g=actor(E.ENTITY_GURGLING,2,"ChargeRight",1)
    g.V1,g.Velocity=Vector(0,1.3),Vector(2.5,0)
    local f=scene({g}).foes[1]
    check("Turdling V1 leads the sprite without discarding inertia",
        f.pathY and f.pathY[6]>200 and f.pathX[1]>320)
    g.V1=Vector(0,0)
    check("Reject a missing charge bearing",not scene({g}).foes[1].pathX)
    local stop=actor(E.ENTITY_GURGLING,2,"Stop",6)
    stop.V1=Vector(1.3,0)
    local s=scene({stop})
    local warnings=0
    for _,h in ipairs(s.hazards) do
        if h.hazard=="landing" and h.sourceId==stop.InitSeed and h.safeFor==1 then
            warnings=warnings+1
        end
    end
    check("Reserve four Dip launches, not a continued charge",warnings==4 and not s.foes[1].pathX)
    local walk=actor(E.ENTITY_GURGLING,2,"WalkRight",2)
    walk.V1=Vector(1.3,0)
    check("Discard stale V1 while walking",not scene({walk}).foes[1].pathX)
    local q=actor(E.ENTITY_CHUB,2,"WalkAttack01Down",1)
    q.V1=Vector(0,1)
    local head=scene({q})
    check("Queen head announces a charge",head.chargeThreat)
    check("Queen acceleration matches the first step",math.abs(head.foes[1].pathY[1]-182.96)<0.01)
    local body=actor(E.ENTITY_CHUB,2,"WalkBody01",1)
    body.V1=Vector(0,1)
    check("Body segments never announce a second charge",not scene({body}).foes[1].rushX)
end

do
    local function shot(flags,age,x,y,vx,vy,source,enabled)
        local e=fakeEntity(E.ENTITY_PROJECTILE,x,y)
        e.ProjectileFlags,e.FrameCount,e.SpawnerType=flags,age,source or E.ENTITY_MEGA_MAW
        e.Velocity,e.Size=Vector(vx,vy),5
        e.HasProjectileFlags=function(self,key) return self.ProjectileFlags & key~=0 end
        local s=scene({e,fakeEntity(E.ENTITY_HORF,220,300)},enabled)
        return s.hazards[1]
    end
    -- Compare against subsequent recorded positions, not the integrator.
    local w=shot(4202496,29,297.51624,333.71246,-0.652058,3.946495)
    check("Mega Wiggle crosses its velocity ray",w.pathX and
        math.abs(w.pathX[5]-312.67584)<0.01 and math.abs(w.pathY[5]-356.48843)<0.01)
    local ring=shot(4202496,0,320,220,0,7)
    check("Faster ring has a different initial phase",math.abs(ring.pathX[1]-320.34283)<0.01)
    local z=shot(10368,14,294.11847,258.66595,7.525415,-7.322437)
    check("Orbit moves before turning",z.pathX and math.abs(z.pathX[1]-301.64389)<0.01)
    check("Orbit turn decays with age",math.abs(z.pathX[5]-337.78424)<0.01 and
        math.abs(z.pathY[5]-230.39842)<0.01)
    check("Ignore the same flags from other spawners",not shot(4202496,0,320,220,4,0,E.ENTITY_HORF).pathX)
    check("No phase guess for unobserved ring speeds",not shot(4202496,0,320,220,4.5,0).pathX)
    check("Never override a slowed bullet",not shot(4202496 | ProjectileFlags.SLOWED,0,320,220,4,0).pathX)
    check("Projectile curves respect attackWindows",not shot(10368,0,320,220,10,0,nil,false).pathX)
end

do
    local adult=actor(E.ENTITY_GEMINI,0,"WalkHori",2)
    adult.Velocity=Vector(1,2)
    local child=actor(E.ENTITY_GEMINI,10,"Idle",1)
    child.Position,child.InitSeed=Vector(160,220),24
    check("Do not infer a tether from a lone adult",not scene({adult}).pursuit)
    check("Keep tracking the attached twin through recoil",scene({adult,child}).pursuit)
end

-- S9ZN GL62: one regenerating Globin and several walking along the wall.
do
    local lead=fakeEntity(E.ENTITY_GLOBIN,268,264)
    local rear=fakeEntity(E.ENTITY_GLOBIN,210,235)
    local idle=fakeEntity(E.ENTITY_GLOBIN,237,296)
    lead.Velocity,rear.Velocity=Vector(3.3,0.2),Vector(4.2,1.6)
    local s=scene({idle,rear,lead})
    check("Track the nearest moving leader independently of list order",
        s.pursuit and s.pursuit.id==lead.InitSeed and s.pursuit.pace>=4.5)
    check("Keep all of the followers in the collision sweep",#s.hazards==3)
    check("A missing flanker does not switch a pair to the column model",not scene({lead,rear}).pursuit)
    check("No single leader override with an incoming projectile",
        not scene({idle,rear,lead,fakeEntity(E.ENTITY_PROJECTILE,320,340)}).pursuit)
    idle.Position=Vector(320,360)
    check("A flanker reactivates joint evaluation",not scene({lead,idle,rear}).pursuit)
end
