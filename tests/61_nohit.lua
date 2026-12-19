-- Exercise the actual observation path. No fixture changes player health
-- or feeds a future position to the controller.
local Pilot=include("speedrun_ai.pilot")
local Items=include("speedrun_ai.items")
local Build=include("speedrun_ai.build")
local cfg=include("speedrun_ai.config")
local E=EntityType
local function fixture(t,variant,x,y)
    local p,r,e=fakePlayer(),fakeRoom(),fakeEntity(t,x or 320,y or 280)
    world.p,world.room,world.level,world.entities,world.time,world.paused=p,r,fakeLevel(),{e},0,false
    r.clear,p.Position=false,Vector(320,360)
    e.InitSeed,e.Variant,e.FrameCount,e.anim,e.frame=101,variant,1,"Idle",1
    e.V1,e.TargetPosition=Vector(0,0),Vector(0,0)
    e.ToNPC,e.GetSprite=function(self) return self end,function(self) return self end
    function e:GetAnimation() return self.anim end
    function e:GetFrame() return self.frame end
    local ai=Pilot.new(cfg)
    local function tick(anim,frame)
        e.anim,e.frame=anim or "Idle",frame or 1
        world.time,r.frame=world.time+1,world.time+60
        ai:tick(Game(),p)
        local h={}
        for _,v in ipairs(ai.frame.hazards) do
            if not h[v.hazard] then h[v.hazard]={} end
            table.insert(h[v.hazard],v)
        end
        return h,ai.frame
    end
    return tick,e,p,r,ai
end

do
    local tick,e=fixture(E.ENTITY_PROJECTILE,0,320,334)
    e.Velocity,e.FrameCount,e.Size=Vector(0,3.5),22,5
    local flag=ProjectileFlags.SINE_VELOCITY
    function e:HasProjectileFlags(f) return f==flag end
    local h,s=tick()
    local z=s.steps[1][1]
    check("Stationary phase does not use the mean velocity",z.by>334 and z.by<335)
    check("The reported velocity is retained",h.shot[1].vy==3.5)
    e.FrameCount=36
    h,s=tick()
    check("Approach at twice the reported speed",s.steps[1][1].by>347.8)
    cfg.attackWindows=false
    h,s=tick()
    check("Sine prediction opt-out",s.steps[1][1].by==341)
    cfg.attackWindows=true
    flag=ProjectileFlags.BLUE_FIRE_SPAWN
    check("Leave space for fire on landing",tick().shot[1].r>=17)
    flag=ProjectileFlags.SLOWED
    h,s=tick()
    check("Recognize explicit slowing before two samples",s.steps[1][1].by==337.5)
    flag=0
    h,s=tick()
    check("Do not retain a removed slowing flag",s.steps[1][1].by==341)
    check("Ordinary shots still fit through gaps",h.shot[1].r==5)
    e.SpawnerType,e.Height,e.FallingSpeed,e.FallingAccel=E.ENTITY_MONSTRO,-104,0,0.3
    check("A high lob leaves time to cross",tick().shot[1].safeFor>10)
    flag=ProjectileFlags.ANY_HEIGHT_ENTITY_HIT
    check("Respect hits at any height",not tick().shot[1].safeFor)
    flag,e.Height=0,-34
    check("Resume dodging before landing",not tick().shot[1].safeFor)
end

do
    local tick,e,p,r=fixture(E.ENTITY_PITFALL,2)
    e.IsActiveEnemy=function() return false end
    e.CollisionDamage,e.HitPoints,e.EntityCollisionClass,e.Size=0,0,0,30
    e.Velocity=Vector(0,8.75)
    r.clear=true
    local h,s=tick("Appear",4)
    check("An opening pit is not an attack target",#s.foes==0 and s.urgent and h.pitfall[1].safeFor==5)
    check("Ignore closed pits",not tick("Disappear",3).pitfall)
    e.Variant,e.Velocity,e.EntityCollisionClass=1,Vector(0,0),3
    h,s=tick("Suction",3)
    check("Standing pitfalls remain in the route costs",s.avoid[1]==h.pitfall[1])
    cfg.attackWindows=false
    check("Pit forecast opt-out",not tick("Suction",3).pitfall)
    cfg.attackWindows=true
    local b=Build.read(p)
    local id=CollectibleType.COLLECTIBLE_EXPLOSIVO
    check("Leave Explosivo for a reroll on the fast route",Items.rate(id,b,p,cfg,{Quality=3})==0)
    p.items[CollectibleType.COLLECTIBLE_PYROMANIAC]=true
    check("Reassess explosive tears after immunity",Items.rate(id,Build.read(p),p,cfg,{Quality=3})>48)
end

do
    local tick,e,p=fixture(E.ENTITY_HEART,0)
    local h=tick("HeartAttack",9)
    check("Forecast the exposed cardinal lanes",#h.landing>=3)
    for _,shot in ipairs(h.landing) do
        local gap=math.abs(shot.pathX[6]-e.Position.X)+math.abs(shot.pathY[6]-e.Position.Y)
        check("Wind-up precedes two steps of flight",shot.safeFor==3 and gap==24)
    end
    check("Actual projectiles replace the volley",not tick("HeartAttack",13).landing)
    local test,boss,player=fixture(E.ENTITY_PIN,2)
    local beam=test("Attack3Charge",22).beam[1]
    check("Reserve the early Frail beam",beam.safeFor==3 and beam.dy>1300)
    player.Position=Vector(400,280)
    check("A sidestep must leave the predicted ray",test("Attack3Charge",23).beam[1].dx==0)
    check("Charge forecast resets on interruption",not test("Idle",1).beam)
    check("A new shot uses a fresh lock",test("Attack3ShootRight",1).beam[1].dx>1300)
    test("Idle",1)
    for frame=8,27 do test("Attack3Charge",frame) end
    for age=0,28 do test("Attack3ShootRight",1) end
    local nextBeam=test("Attack3ShootRight",1).beam[1]
    check("Allow for a delayed shot after a silent charge",nextBeam.safeFor==16)
    local ray=fakeEntity(E.ENTITY_LASER,320,280)
    ray.Variant,ray.SpawnerType,ray.SpawnerVariant,ray.Timeout=1,E.ENTITY_PIN,2,20
    function ray:ToLaser() return self end
    function ray:IsCircleLaser() return false end
    function ray:GetEndPoint() return Vector(580,280) end
    world.entities={boss,ray}
    check("Live laser takes over the warning",#test("Attack3ShootRight",1).beam==1)
    world.entities={boss}
    check("No stale virtual ray after the real one",not test("Attack3ShootRight",1).beam)
end

do
    local tick,e,hero=fixture(E.ENTITY_WIDOW,0,333,281)
    e.Size,hero.Position=35,Vector(154,281)
    e.V1,e.Velocity,e.EntityCollisionClass=Vector(-7,0.1),Vector(-6.08,0.06),0
    local warning=tick("Jump",8).landing[1]
    check("Predict Widow impact from V1",math.abs(warning.x-111)<3 and warning.safeFor==9)
    check("Keep sliding after touchdown",warning.pathX[15]<warning.pathX[12])
    check("Do not keep a stale jump",not tick("Idle",1).landing)
    local test,boss,p=fixture(E.ENTITY_FAMINE,0,293,279)
    p.Position=Vector(444,280)
    boss.TargetPosition,boss.Velocity=Vector(320,280),Vector(-1,0)
    local dash=test("AttackDashStart",20).landing[1]
    check("Back-up velocity is not the dash direction",dash.pathX[3]<293 and dash.pathX[10]>360)
    check("Switch back to the observed body after launch",not test("AttackDashStart",27).landing)
    local head,g=fixture(E.ENTITY_GURDY_JR,0)
    g.TargetPosition=Vector(0,4)
    local path=head("Attack03Start",1).body[1]
    check("Gurdy accelerates from rest",path.pathY[5]>320 and path.pathX[5]==320)
    check("No acceleration in idle",not head("Idle",1).body[1].pathX)
end

do
    local tick,e=fixture(E.ENTITY_LASER,1)
    e.SpawnerType,e.SpawnerVariant,e.AngleDegrees=E.ENTITY_VIS,0,180
    e.PositionOffset=Vector(0,-20)
    function e:ToLaser() return self end
    function e:IsCircleLaser() return false end
    function e:GetEndPoint() return Vector(40,260) end
    check("Vis horizontal contact ignores the render offset",tick().beam[1].dy==0)
    e.AngleDegrees=178
    check("Do not flatten a sloped beam",tick().beam[1].dy==-20)
    e.AngleDegrees=90
    function e:GetEndPoint() return Vector(0,0) end
    check("Use a valid angle with a missing first endpoint",tick().beam[1].dy>1300)
end

local lab=dofile(TEST_ROOT.."/bench/escape.lua")
do
    local tick,b,p=fixture(E.ENTITY_BOMB,BombVariant.BOMB_HOT,455,199)
    function b:ToBomb() return self end
    b.SpawnerType,b.RadiusMultiplier,b.IsFetus=E.ENTITY_LITTLE_HORN,1,false
    p.Position,b.Velocity=Vector(405,194),Vector(-13.9,-2.1)
    local h,s=tick()
    check("Contact fire and blast are separate threats",h.fire and h.blast and s.urgent and s.chargeThreat)
    b.SpawnerType=E.ENTITY_PLAYER
    h=tick()
    check("Do not treat the player's own hot bomb as enemy fire",not h.fire and h.blast)
    b.SpawnerType,b.Variant=E.ENTITY_LITTLE_HORN,BombVariant.BOMB_NORMAL
    check("Ordinary bombs still forecast only the blast",not tick().fire)
    local read,horn,hero,room,ai=fixture(E.ENTITY_LITTLE_HORN,0,478,202)
    hero.Position=Vector(404,192)
    read()
    check("Reserve room to turn before the first hot bomb sample",ai.command.target.near>=140)
    cfg.attackWindows=false
    read()
    check("Throw spacing follows the attack prediction switch",not ai.command.target.thrower)
    cfg.attackWindows=true
end
for _,n in ipairs({5,6,13,14,21,22}) do
    local row=lab.pincer(n)
    check("Escape two approaching bombs at normal speed "..n,row.gap>=90 and row.damage==0)
end
for _,n in ipairs({5,6,29,30,101,102,125,126}) do
    local row=lab.chest(n)
    check("Use both ends of the aisle at normal speed "..n,row.gap>=90 and row.damage==0)
end
for _,n in ipairs({193,194,199,200,297,301,320,373}) do
    local row=lab.chest(n)
    check("Route around the pursuing bomb and spikes "..n,row.damage==0 and not row.pushes)
end

do
    local Resource=include("speedrun_ai.resources")
    local tick,e,p=fixture(E.ENTITY_MULLIGAN,0)
    e.CollisionDamage=0
    local h,s=tick()
    check("Reserve the death burst without body damage",h.landing[1].r>=80 and not h.body)
    e.Variant=2
    check("Reserve the alternate burst without body damage",tick().landing[1].r>=80)
    e.Variant=1
    check("Do not extend a burst to unrelated variants",not tick().landing)
    local chest={variant=PickupVariant.PICKUP_REDCHEST,sub=1,price=0}
    check("Do not approach a risky optional red chest",Resource.pickup(chest,s,p,cfg)==nil)
    s.build.immune=true
    check("Reassess after blast immunity",Resource.pickup(chest,s,p,cfg)~=nil)
end

do
    local tick,e=fixture(E.ENTITY_GEMINI,12)
    local h=tick()
    check("A ghost baby can fire down the current row",h.beam[1].dy==0 and h.beam[1].safeFor>0)
    e.Variant=2
    check("The main twin does not emit the same warning",not tick().beam)
    local fly,plum=fixture(E.ENTITY_BABY_PLUM,0)
    plum.Velocity=Vector(11.5,-7.5)
    local warning=fly().landing[1]
    check("Leave space for a volley behind fast movement",warning.x==plum.Position.X and warning.expires==10)
    plum.Velocity=Vector(2,-2)
    check("Release the trail for slow movement",not fly().landing)
end

do
    local tick,e=fixture(E.ENTITY_VIS,1)
    e.V1=Vector(0,0)
    local function ray(x,u)
        local h=fakeEntity(E.ENTITY_LASER,x,280)
        h.ToLaser=function(self) return self end
        h.IsCircleLaser=function() return false end
        h.GetEndPoint=function() return Vector(u,260) end
        h.Variant,h.Size,h.Timeout=1,16,1
        return h
    end
    local left,right=ray(314,40),ray(326,600)
    world.entities={e,left,right}
    local beams=tick().beam
    check("Opposite rays share an offset",beams[1].dy==0 and beams[2].dy==0 and not beams[1].expires)
    right.AngleDegrees=12
    beams=tick().beam
    check("An oblique ray cannot certify its counterpart",beams[1].dy==-20 and beams[2].dy==-20)
    right.AngleDegrees=nil
    world.entities={e,right}
    check("An unmatched ray keeps its measured endpoint",tick().beam[1].dy==-20)
end

do
    local tick,e,p=fixture(E.ENTITY_DINGLE,0,334,340)
    p.Position=Vector(184,314)
    e.Velocity=Vector(-9.5,-1.3)
    local h,s=tick()
    check("Dingle accelerates through a firing lane",s.chargeThreat and h.body[1].pathX[8]<240)
    e.Variant=1
    check("A second charge can begin diagonally",tick().body[1].pathY[6]<333)
    e.Velocity=Vector(-3,0)
    check("A slow roll is not an accelerating dash",not tick().body[1].pathX)
end

do
    -- Two shallow side pockets share one breakable exit. The closest
    -- Gaper has no firing axis. Require a shot at the actual opening.
    local map="################x.x.....xxxxx##........x..xx##.......xx.xxx##.......p....x##.......xx.xxx##........x..xx##x.x.....xxxxx################"
    local move=dofile(TEST_ROOT.."/bench/movement.lua")
    for _,sign in ipairs({1,-1}) do
        local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
        world.p,world.room,world.level,world.paused=p,r,l,false
        local function x(u) return 320+sign*(u-320) end
        world.entities={fakeEntity(E.ENTITY_GAPER,x(480),360),fakeEntity(E.ENTITY_GAPER,x(480),200),
            fakeEntity(E.ENTITY_GAPER,x(520),280)}
        r.clear,p.Position=false,Vector(320,400)
        for i=0,#map-1 do
            local c=map:sub(i+1,i+1)
            if c=="x" or c=="p" then
                local tile=c=="p" and GridEntityType.GRID_POOP or GridEntityType.GRID_ROCK
                r:put(7+sign*(i%15-7),i//15,tile,GridCollisionClass.COLLISION_SOLID)
            end
        end
        move.refresh(r)
        local ai,opened=Pilot.new(cfg),false
        for t=1,150 do
            world.time,r.frame=t,t
            local c=ai:tick(Game(),p)
            if ai.frame.clearBlock and c.sx==sign and math.abs(p.Position.Y-280)<12 then
                opened=true
                break
            end
            move.step(p,c,r)
        end
        check("Aim through the shared opening "..sign,opened)
    end
end
