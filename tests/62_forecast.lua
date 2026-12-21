-- Fixed-anchor orbits and attack timing seen in normal-speed captures.
local E=EntityType
local Forecast=include("speedrun_ai.forecast")
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
do
    local function warnings(variant,age,vx,immune,enabled)
        local s={p={x=170,y=280,r=10,vx=1,vy=0},build={immune=immune},attackWindows=enabled,
            bombs={{x=375,y=280,vx=0,vy=0,r=80,age=age,variant=BombVariant.BOMB_TROLL},
                   {x=320,y=280,vx=vx,vy=0,r=80,age=24,variant=variant,hunter=variant==BombVariant.BOMB_SUPERTROLL}}}
        Forecast.bombs(s)
        Forecast.bombs(s)
        return s
    end
    local troll=BombVariant.BOMB_TROLL
    local s=warnings(troll,35,0,false,true)
    check("Warn once before a neighbouring bomb can move into the loot path",
        s.urgent and #s.bombLanes==1 and Forecast.bombCost(s.bombLanes,215,280)>Forecast.bombCost(s.bombLanes,215,400))
    check("No early chain reaction",not warnings(troll,25,0,false,true).bombAlert)
    check("No chain prediction on ordinary placements",not warnings(BombVariant.BOMB_NORMAL,35,0,false,true).bombAlert)
    check("Blast immunity suppresses the warning",not warnings(troll,35,0,true,true).bombAlert)
    check("The opt-out also covers chained motion",not warnings(troll,35,0,false,false).bombAlert)
    check("Watch a launched bomb before it reaches the old proximity threshold",warnings(troll,35,-13,false,true).urgent)
    check("Replan for a fast approaching hunter",warnings(BombVariant.BOMB_SUPERTROLL,35,-13,false,true).kickedHunter)
    check("Ordinary pursuit is not a sudden impulse",not warnings(BombVariant.BOMB_SUPERTROLL,35,-8,false,true).kickedHunter)
    check("Do not cancel an escape for a departing hunter",not warnings(BombVariant.BOMB_SUPERTROLL,35,13,false,true).kickedHunter)
    local chain=dofile(TEST_ROOT.."/bench/chain.lua")
    for _,seed in ipairs({1,2,7,17,55,203,325,369,601,2331,2728,3077,3222,3267,3311,3312,3492,3680,3692,5197,3280,3446}) do
        local row=chain(seed)
        check("Wait out pushed bombs and recover the pickup #"..seed,row.clear and row.damage==0)
    end
end
do
    local chain=dofile(TEST_ROOT.."/bench/chain.lua")
    for _,seed in ipairs({3222,6953,4640}) do
        local row=chain(seed)
        local pushed=chain(seed,false,true)
        check("Avoid crossing the moving hunter #"..seed,row.body>26 and row.bumps==0)
        check("No change from a push without overlap #"..seed,pushed.gap==row.gap and pushed.ticks==row.ticks)
    end
    local dash=dofile(TEST_ROOT.."/bench/dash.lua")
    check("Do not drift back under a rush at the wall",dash(1793).finish>60 and dash(2452).finish>45)
    for _,seed in ipairs({23,48,68,138,144,178,262,284,478,732,3804}) do
        local row=dash(seed)
        check("Avoid the charging body and fires #"..seed,row.gap>0 and row.damage==0)
    end
end
do
    local twins=dofile(TEST_ROOT.."/bench/twins.lua")
    for seed=1,4 do
        local row=twins(seed,false,true)
        check("Use rock cover without crossing the ghost lane #"..seed,
            row.ticks==36 and row.body>0 and row.trail>0 and row.warning>0)
    end
    for _,seed in ipairs({522,785,1044,1064,1433,3712}) do
        check("Do not rush the turn too early #"..seed,twins(seed,false,false).damage==0)
    end
    for _,seed in ipairs({401,477,650,1015,1446,1985,1605,2172,3824}) do
        check("Keep the original exit when there is space #"..seed,twins(seed,false,true).damage==0)
    end
end
do
    local twins=dofile(TEST_ROOT.."/bench/twins.lua")
    for _,seed in ipairs({3955,4503,3838,4508}) do
        local short=twins(seed,false,false)
        local medium=twins(seed,false,true)
        local trace={}
        local long=twins(seed,trace,"endurance")
        check("Longer window preserves the first 24 and 36 frames #"..seed,
            #trace==60 and long.gap24==short.gap and long.gap36==medium.gap and long.shots36==medium.shots)
        check("Avoid the corner and warning through the turn #"..seed,medium.gap>0 and medium.warning>0)
        if seed==3838 or seed==4508 then
            check("Keep space behind the rock #"..seed,long.damage==0 and long.warning>0)
        end
    end
    for _,seed in ipairs({67,118,288,352}) do
        local row=twins(seed,false,"endurance")
        check("Reject a late interception unless the flank stays open #"..seed,
            row.damage==0 and row.warning>=0)
    end
    check("Do not backtrack after the runner reaches the rock",twins(5492,false,false).damage==0)
    check("Preserve the faster open exit during a beam",twins(477,false,"pulse").damage==0)
    local rays={}
    local pulse=twins(3955,rays,"pulse")
    local count=0
    for _,sample in ipairs(rays) do if sample.firing then count=count+1 end end
    check("Active beam has its own exposure window",count==7 and pulse.rayGap<math.huge
        and not rays[pulse.phase-1].firing and rays[pulse.phase].firing)
end
do
    local danger=include("speedrun_ai.danger")
    local function predict(options)
        local o=options or {}
        local p={x=320,y=280,r=10,vx=0,vy=0,inv=0}
        local h={hazard="body",type=10,variant=0,id=1,x=360,y=280,r=13,weight=1,
                 vx=o.vx or -5,vy=0,priority=0,safeFor=o.wait,chaser=o.chaser}
        local m={tracksAt=o.time or 9,tracks={[o.id or 1]={type=o.type or 10,variant=o.variant or 0,
            x=o.x or h.x-h.vx,y=h.y,vx=h.vx,vy=o.dv or 1}}}
        if o.path then
            h.pathX,h.pathY={},{}
            for _,t in ipairs(danger.times) do h.pathX[t],h.pathY[t]=h.x+h.vx*t,h.y end
        end
        local s={p=p,time=10,hazards={h},attackWindows=o.enable~=false,fight=true,
                 build={moveSpeed=o.speed or 8.7,melee=o.melee,range=260}}
        danger.prepare(s,m,cfg)
        return s.steps,h
    end
    local steps,h=predict()
    local a,b,c=table.unpack(steps[4])
    check("Full-weight straight body and two short bends",#steps[1]==3 and #steps[4]==3
        and #steps[5]==1 and a.weight==1 and b.weight==0.3 and c.weight==0.3)
    check("Symmetric turns leave the observed body and collision geometry intact",
        h.vx==-5 and h.vy==0 and not h.pathX and a.bx==320 and a.by==280
        and math.abs(b.by+c.by-560)<1e-6 and math.abs(b.by-280)>10
        and b.bx==c.bx and b.r==a.r and c.r==a.r)
    check("No gaps between successive bend segments",steps[3][2].bx==b.ax and steps[3][2].by==b.ay)
    local delayed=predict({wait=4})
    check("Bends respect inactive frames",#delayed[1]==0 and #delayed[2]==0 and #delayed[3]==3)
    local fast=predict({chaser=true,vx=-8})
    local lead=predict({chaser=true,vx=-8,speed=11.3})
    check("Keep the lateral lane against a matching pursuer",#fast[4]==1 and #lead[4]==3)
    for name,o in pairs({straight={dv=0},slow={vx=-2.6},stale={time=8},jump={x=500},
        different={type=11},variant={variant=1},fresh={id=2},melee={melee=true},
        disabled={enable=false},known={path=true}}) do
        local ignored=predict(o)
        check("No extra turn penalty for "..name,#ignored[4]==1)
    end
end
do
    local trial=dofile(TEST_ROOT.."/bench/scenes.lua")
    for _,seed in ipairs({1024,1048,2003,125241}) do
        local result=trial("cross",seed,false,false)
        check("Revalidate the escape through overlapping shots #"..seed,result.clear and result.damage==0)
    end
    for _,seed in ipairs({7,161,493}) do
        local result=trial("steering",seed,false,false)
        check("Do not trade a side exit for a straight retreat #"..seed,result.ticks==36 and result.gap>=0)
    end
end
local function scene(t,x,y)
    local e=fakeEntity(t,x,y)
    world.p,world.room,world.level=fakePlayer(),fakeRoom(),fakeLevel()
    world.room.clear=false
    world.time,world.entities=0,{e}
    e.anim,e.frame,e.TargetPosition="Walk",1,Vector(0,0)
    e.GetSprite=function(self) return self end
    e.GetAnimation=function(self) return self.anim end
    e.GetFrame=function(self) return self.frame end
    local localCfg={}
    for k,v in pairs(cfg) do localCfg[k]=v end
    local pilot=Pilot.new(localCfg)
    return function(anim,frame,tx,ty)
        world.time=world.time+1
        world.room.frame=world.time+10
        e.anim,e.frame,e.TargetPosition=anim,frame,Vector(tx,ty)
        pilot:tick(Game(),world.p)
        local warnings={}
        for _,h in ipairs(pilot.frame.hazards) do
            if h.sourceId==e.InitSeed then warnings[#warnings+1]=h end
        end
        return warnings,pilot.frame
    end,e,localCfg
end

do
    local tick,e,c=scene(E.ENTITY_DINGLE,410,280)
    local w,s=tick("BeforeSlide",1,0,0)
    check("No early retreat during a distant windup",not s.preparing)
    w,s=tick("BeforeSlide",20,0,0)
    check("Reserve a side step without inventing contact",#w==0 and s.preparing
        and s.chargeThreat and Forecast.cost(s.preparing,320,280,14)>Forecast.cost(s.preparing,320,230,14))
    local reserve=s.preparing[1].reserve
    w,s=tick("Idle",0,0,0)
    check("No warning after interrupted charge",not s.preparing)
    w,s=tick("Slide",3,0,0)
    check("Early slow slide still gives a warning",s.preparing and s.preparing[1].at>3)
    e.Velocity=Vector(-15,0)
    w,s=tick("Slide",4,0,0)
    check("Measured movement takes over on launch",not s.preparing and s.foes[1].pathX)
    e.Velocity=Vector(0,0)
    e.Variant=1
    w,s=tick("BeforeSlide",20,0,0)
    check("Dangle telegraphs the same slide with a faster follow-up",s.preparing and s.preparing[1].reserve>reserve)
    e.Variant=2
    w,s=tick("BeforeSlide",20,0,0)
    check("Unknown variant has no assumed cue",not s.preparing)
    e.Variant,c.attackWindows=0,false
    w,s=tick("BeforeSlide",20,0,0)
    check("Windup forecasts honour the opt-out",not s.preparing)
    local slow=scene(E.ENTITY_DINGLE,410,280)
    world.p.MoveSpeed=0.8
    w,s=slow("BeforeSlide",20,0,0)
    check("Leave more room for a slower start",s.preparing[1].reserve>reserve)
end

do
    local tick=scene(E.ENTITY_PEEP,320,180)
    local _,early=tick("Attack02",9,0,0)
    check("An early scatter can start withdrawal without moving the nominal release",
        early.preparing and early.preparing[1].at==22 and Forecast.cost(early.preparing,320,280,14)>0)
    local _,s=tick("Attack02",22,0,0)
    check("Scatter uses distance without a fabricated aim point",
        s.preparing and Forecast.cost(s.preparing,320,280,14)>Forecast.cost(s.preparing,400,280,14))
    _,s=tick("Attack02",33,0,0)
    check("A spread can continue after the first pool",s.preparing and s.preparing[1].at==0)
    _,s=tick("Attack02",36,0,0)
    check("Release the scatter preference",not s.preparing)
    world.p.CanFly=true
    _,s=tick("Attack02",23,0,0)
    check("Ground attack ignored in flight",not s.preparing)
    local other=scene(E.ENTITY_DARK_ONE,320,180)
    _,s=other("Attack02",22,0,0)
    check("Same animation on another actor does not imply ground damage",not s.preparing)
end

do
    local tick,e,c=scene(E.ENTITY_THE_HAUNT,325,170)
    e.Velocity=Vector(-5,0)
    local warnings,s=tick("LaserNoSkin",8,0,0)
    check("Leave the projected column without fabricating a beam",
        #warnings==0 and s.preparing and s.preparing[1].sweep==-40)
    warnings,s=tick("IdleNoSkin",1,0,0)
    check("An interrupted emitter warning expires immediately",not s.preparing)
    warnings,s=tick("LaserNoSkin",18,0,0)
    check("The live ray takes over at release",not s.preparing)
    e.Velocity=Vector(0,4)
    warnings,s=tick("LaserNoSkin",10,0,0)
    check("Vertical motion is not a sideways sweep",not s.preparing)
    e.Velocity,c.attackWindows=Vector(-5,0),false
    warnings,s=tick("LaserNoSkin",8,0,0)
    check("Disable the sliding emitter forecast",not s.preparing)
end

do
    local tick,e,c=scene(E.ENTITY_WIDOW,343,222)
    e.Variant,e.Size,e.V1=1,35,Vector(7,0.2)
    e.ToNPC=function(self) return self end
    local w=tick("Jump",8,0,0)
    check("Second Widow caps the outside wall",#w==1 and w[1].x<=545 and w[1].pathX[21]<=545)
    e.Position,e.V1=Vector(447,176),Vector(-6.9,1.1)
    w=tick("Jump",1,0,0)
    check("Second Widow moves left on a negative V1",#w==1 and w[1].x<230 and w[1].x>190)
    check("No stale warning after the slide",#tick("Jump",20,0,0)==0)
    c.attackWindows=false
    check("Second Widow opt out",#tick("Jump",10,0,0)==0)
end

do
    local tick,e,c=scene(E.ENTITY_SISTERS_VIS,450,280)
    check("Move before the first laser entity",#tick("LaserStartSide",25,-180,0)==0)
    local w,s=tick("LaserStartSide",26,-180,0)
    check("Relative horizontal beam locks left",#w==1 and w[1].dx<0 and w[1].dy==0
        and w[1].safeFor==14 and w[1].r==28 and s.incoming)
    w=tick("LaserStartSide",40,120,-35)
    check("Right side warning remains through frame 40",w[1].dx>0 and w[1].safeFor==0)
    check("No fabricated direction during taunt",#tick("Taunt",31,212,3)==0 and #tick("LaserStartSide",32,0,0)==0)
    c.attackWindows=false
    check("Side warning opt out",#tick("LaserStartSide",38,-100,2)==0)
    c.attackWindows,e.Variant=true,1
    check("Unmeasured variant left alone",#tick("LaserStartSide",38,-100,2)==0)
end

do
    local tick,e,c=scene(E.ENTITY_DARK_ONE,184,280)
    local _,before=tick("Charge",21,0,0)
    local _,due=tick("Charge",22,0,0)
    local _,late=tick("Charge",25,0,0)
    check("A late charge stays imminent without shifting the original launch",
        before.preparing[1].at==due.preparing[1].at+1 and due.preparing[1].at==late.preparing[1].at)
    local _,expired=tick("Charge",26,0,0)
    check("Bound the extra wait on a stalled charge",not expired.preparing)
    e.Velocity=Vector(8,0)
    local _,launched=tick("Charge",22,0,0)
    check("Release the sidestep on observed dash motion",not launched.preparing)
    e.Velocity=Vector(0,0)
    tick("Charge",23,0,0)
    local _,cancelled=tick("Walk",24,0,0)
    check("Release the sidestep on cancellation",not cancelled.preparing)
    e.Velocity=Vector(17,0)
    local _,s=tick("Charge",24,0,0)
    check("Close an oncoming lane before contact",s.chargeThreat and s.urgent)
    e.Velocity=Vector(-17,0)
    _,s=tick("Charge",24,0,0)
    check("Do not dodge an already retreating body",not s.chargeThreat)
    e.Velocity=Vector(17,0)
    world.p.Velocity=Vector(4,0)
    _,s=tick("Charge",24,0,0)
    check("Relative speed matters when travelling together",not s.chargeThreat)
    world.p.Velocity=Vector(0,0)
    c.attackWindows=false
    _,s=tick("Charge",24,0,0)
    check("Disable extra approach prediction",not s.chargeThreat)
end

do
    local windup=dofile(TEST_ROOT.."/bench/windup.lua")
    for _,seed in ipairs({510,1512,2187,3009,2369,2882,2891,1256}) do
        local result=windup(seed,false)
        check("Keep clearance against early release #"..seed,
            result.phase<0 and result.damage==0 and result.gap>1)
    end
    for _,seed in ipairs({923,1049,3026}) do
        local result=windup(seed,false)
        check("Keep lateral travel during a delayed charge #"..seed,
            result.damage==0 and result.gap>5 and result.shots>=2)
    end
end

do
    local tick,e,c=scene(E.ENTITY_MULLIGAN,185,280)
    e.CollisionDamage,e.Variant,e.Velocity=0,2,Vector(5,0)
    local warnings,s=tick("Walk",1,0,0)
    check("Keep one axis open against a closing non-contact blast source",
        s.closingBurst and #warnings==1 and warnings[1].r==83)
    e.Velocity=Vector(-5,0)
    warnings,s=tick("Walk",2,0,0)
    check("No corner bias for a departing source",not s.closingBurst)
    e.Velocity=Vector(0,5)
    warnings,s=tick("Walk",3,0,0)
    check("No corner bias for a tangential source",not s.closingBurst)
    e.Velocity,e.CollisionDamage=Vector(5,0),1
    warnings,s=tick("Walk",4,0,0)
    check("Keep contact enemies on the body planner",not s.closingBurst)
    e.CollisionDamage,c.attackWindows=0,false
    warnings,s=tick("Walk",5,0,0)
    check("The corner preference respects attackWindows",not s.closingBurst)
end

do
    local tick,e,c=scene(E.ENTITY_REAP_CREEP,309,148)
    check("Skip the distant beam windup",#tick("Attack3BeamStart",8,320,148)==0)
    local w=tick("Attack3BeamStart",14,320,148)
    check("Reap Creep commits to the downward axis",#w==1 and w[1].dx==0 and w[1].dy>0 and w[1].safeFor==9)
    check("Do not double count live rays",#tick("Attack3BeamStart",24,320,148)==0
        and #tick("Attack3BeamLoop",2,320,148)==0)
    e.Position=Vector(290,400)
    check("No inferred direction on an unobserved wall",#tick("Attack3BeamStart",22,320,148)==0)
end

do
    local mem={}
    local function beam(t,id,x,ttl,turn,dx,dy)
        local h={hazard="beam",id=id,type=E.ENTITY_LASER,variant=11,vx=0,vy=0,x=x,y=152,
                 dx=dx or 0,dy=dy or 288,len2=288^2,beamTimeout=ttl,turn=turn or 0}
        Forecast.prepare({attackWindows=true,time=t,hazards={h},foes={}},mem)
        return h
    end
    check("Do not project from a single beam displacement",not beam(1,99,308,30).pathX and not beam(2,99,305,29).pathX)
    local h=beam(3,99,302,28)
    check("Slide along with the moving source",h.pathX[4]==290 and h.pathY[4]==152 and h.vx==0)
    check("Limit extrapolation of the slide",h.pathX[21]==278)
    check("Dropped observations and timer resets invalidate a beam track",
        not beam(5,99,299,26).pathX and not beam(6,99,296,25).pathX and not beam(7,99,293,40).pathX)
    check("Do not inherit a previous beam's movement",not beam(8,98,290,39).pathX)
    check("Leave rotation to existing angle prediction",not beam(9,98,287,38,0.01).pathX)
    check("Do not mistake an orthogonal ray for the same beam",
        not beam(10,98,284,37).pathX and not beam(11,98,281,36).pathX and not beam(12,98,278,35,0,288,0).pathX)
end

do
    local tick,e,c=scene(E.ENTITY_CONJOINED_FATTY,320,180)
    check("No prediction from an old or non-unit target",
        #tick("AttackVert",15,0,1)==0 and #tick("AttackVert",17,2,6)==0)
    local w,s=tick("AttackVert",16,0,1)
    check("Advancing puddles have individual arrival times",#w>=6 and w[1].safeFor==5
        and w[5].y==276 and w[5].safeFor==9 and w[5].r>w[1].r and s.chargeThreat)
    e.Position=Vector(420,280)
    w=tick("AttackHori",22,-1,0)
    check("After emission only forecast future pools",w[1].x==396 and w[1].safeFor==0)
    check("Do not treat a stream behind us as a wall",#tick("AttackHori",22,1,0)==0)
    world.p.CanFly=true
    check("Flying over green pools",#tick("AttackHori",22,-1,0)==0)
    world.p.CanFly,c.attackWindows=false,false
    check("Green attack opt out",#tick("AttackHori",22,-1,0)==0)
end

do
    local tick=scene(E.ENTITY_FAT_SACK,380,270)
    local w=tick("Jump",24,325,280)
    check("Splash forecast is tied to the landing point",#w==1 and w[1].x==325 and w[1].safeFor==11)
    w=tick("Land",5,325,280)
    check("Expanding pool can hit on the following tick",#w==1 and w[1].safeFor==0)
    check("No forecast on a missing target",#tick("Land",3,0,0)==0)
    check("Stop predicting after impact",#tick("Land",7,325,280)==0)
    world.p.CanFly=true
    check("Flight excludes splash forecast",#tick("Jump",25,325,280)==0)
end

do
    local m={}
    local function sample(t,id,phase,anchor,parent,on)
        local f={type=E.ENTITY_ETERNALFLY,variant=0,id=id,r=13,hazard="body",vx=0,vy=0,
            x=anchor+60*math.cos(phase),y=260+50*math.sin(phase)}
        Forecast.observe(f,"Fly",1,anchor,260,parent)
        local s={time=t,attackWindows=on~=false,hazards={f},foes={},p={x=320,y=280,r=10},build={}}
        Forecast.prepare(s,m)
        return f
    end
    for _,dir in ipairs({1,-1}) do
        local omega=dir*math.pi/50
        check("No invented orbit on first sighting",not sample(1,510,0,265).pathX)
        local f=sample(2,510,omega,265)
        check("Signed orbit keeps reported velocity",f.vx==0 and f.vy==0 and
            math.abs(f.pathX[6]-(265+60*math.cos(7*omega)))<1e-6 and
            math.abs(f.pathY[6]-(260+50*math.sin(7*omega)))<1e-6)
        check("Do not join unrelated orbits",not sample(3,511,2*omega,265).pathX)
        check("Drop stale centre and elapsed time",not sample(4,511,3*omega,285).pathX and not sample(6,511,4*omega,285).pathX)
        check("Reject position jump",not sample(7,511,4*omega+1,285).pathX)
        check("Attached fly leaves anchor model",not sample(8,511,5*omega+1,285,true).pathX)
        check("Disable does not carry history",not sample(9,511,6*omega+1,285,false,false).pathX and
            not sample(10,511,7*omega+1,285).pathX)
    end
end
