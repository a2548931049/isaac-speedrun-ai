local Danger=include("speedrun_ai.danger")
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local bench=dofile(TEST_ROOT.."/bench/scenes.lua")

local function reset()
    world.p,world.level,world.room,world.entities=fakePlayer(),fakeLevel(),fakeRoom(),{}
    world.room.clear=false
    return Pilot.new(cfg)
end
do
    local beam={hazard="beam",x=0,y=0,dx=100,dy=0,vx=0,vy=0,len2=10000,turn=math.pi/4}
    check("A rotating beam sweeps the player",Danger.separation(beam,40,40,40,40,0,2)<0.001)
    check("Do not extend rotation beyond the endpoint",Danger.separation(beam,0,130,0,130,0,1)>100)
    beam.dx,beam.len2=0,1
    check("Collapsed beam cannot cover an entire room",Danger.separation(beam,0,130,0,130,0,1)==130^2)
    local ring={hazard="ring",x=0,y=0,vx=0,vy=0,radius=60}
    check("Crossing the ring between samples",Danger.separation(ring,45,0,80,0,0,2)==0)
    check("Inside a ring use the closer edge",Danger.separation(ring,25,0,5,0,0,2)==35^2)
end

do
    local ai=reset()
    local e=fakeEntity(EntityType.ENTITY_BOOMFLY,385,280)
    world.entities={e}
    local c=ai:tick(Game(),world.p)
    check("Avoid finishing an explosive target in contact range",c.sx==0 and c.sy==0)
    world.p.items[CollectibleType.COLLECTIBLE_HOST_HAT]=true
    ai:resetRoom()
    check("No unnecessary delay after gaining immunity",ai:tick(Game(),world.p).sx==1)
    ai=reset()
    local barrel=fakeEntity(EntityType.ENTITY_MOVABLE_TNT,377,280)
    world.entities={barrel,fakeEntity(EntityType.ENTITY_GAPER,475,280)}
    c=ai:tick(Game(),world.p)
    check("Do not fire through a nearby movable TNT barrel",c.sx==0 and #ai.frame.foes==1)
end
do
    local ai=reset()
    local jump=fakeEntity(EntityType.ENTITY_MONSTRO,202,200)
    jump.Size,jump.EntityCollisionClass,jump.TargetPosition=29,0,Vector(80,200)
    jump.GetSprite=function() return {GetAnimation=function() return "Walk" end,GetFrame=function() return 9 end} end
    world.p.Position=Vector(82,200)
    world.entities={jump}
    local c=ai:tick(Game(),world.p)
    local h=ai.frame.hazards[1]
    check("Reserve the landing before short hop collision returns",h and h.hazard=="landing" and h.x<125)
    check("Leave a corner before Monstro lands",c.mx>0.15 or c.my>0.15)
end
do
    local ai=reset()
    local e=fakeEntity(EntityType.ENTITY_PROJECTILE,210,280)
    e.FrameCount,e.Velocity,e.ChangeTimeout,e.ChangeVelocity=12,Vector(1,0),14,18
    e.HasProjectileFlags=function(_,flag) return flag==ProjectileFlags.CHANGE_VELOCITY_AFTER_TIMEOUT end
    world.entities={e,fakeEntity(EntityType.ENTITY_GAPER,550,280)}
    ai:tick(Game(),world.p)
    check("Projectile accelerates on step two of eight",ai.frame.steps[4][1].bx==210+1+7*18)
    e.Velocity=Vector(1,0.07)
    world.time=world.time+1
    ai:tick(Game(),world.p)
    check("Estimate projectile turn rate from live observations",ai.frame.steps[4][1].by>300)
    ai:resetRoom()
    check("A room change discards old movement observations",not ai.mem.projectiles)
end
do
    -- XR76 7ZT1, 4/19. The upward shot at x=296 reported -8 but moved
    -- from y=353 to 341 to 329 in two three-tick intervals. Interpolate
    -- the intervening positions and check the forecast at the crossing.
    local s={p={x=270,y=290,r=10,vx=0,vy=0,inv=0},build={moveSpeed=8.7},hazards={}}
    local h={id=7,hazard="shot",x=296,y=353,vx=0,vy=-8,r=5,weight=1}
    s.hazards[1]=h
    local mem={}
    local function predict(tick,y)
        s.time,h.y=tick,y
        Danger.prepare(s,mem,cfg)
        return s.steps[4][1].by -- eight ticks ahead
    end
    check("Single observation keeps engine speed",predict(1,353)==289)
    check("One short interval is insufficient",predict(2,349)==285)
    check("Track sustained half speed",predict(3,345)==313 and h.vy==-8)
    for t=4,9 do predict(t,357-t*4) end
    check("The shot is still crossing the player lane",predict(10,317)==285
        and Danger.loss(s.steps[4],296,288,296,288)>1000)
    check("Full speed resumes without lag",predict(11,309)==245)
    predict(12,305)
    check("Observation gap clears the estimate",predict(14,297)==233)
    predict(15,293)
    h.id=8
    check("A different shot has independent history",predict(16,289)==225)
    h.accelerating=true
    predict(17,285)
    check("Leave scripted acceleration to its predictor",predict(18,281)==217)
end
for _,seed in ipairs({28,52,64,80,100,101}) do
    local row=bench("cover",seed)
    check("Clear narrow firing lane "..seed,row.clear and row.ticks<220)
end
for _,seed in ipairs({1,2,3,4}) do
    local row=bench("shell",seed)
    check("Bait a closed Host behind an obstacle "..seed,row.clear and row.damage==0)
end
