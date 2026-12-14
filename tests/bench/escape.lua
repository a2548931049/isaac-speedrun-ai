-- Short, closed-loop reconstructions. Only the harness knows contact
-- times. The controller sees the same room entities as in a normal run.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local E,G=EntityType,GridEntityType
local min,max,sqrt=math.min,math.max,math.sqrt
local cases={}

local function start(seed,room,level)
    local n=seed-1
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.paused,world.entities=p,r,l,false,{}
    r.blocks,l.stage={},level
    local side=n%2==0 and 1 or -1
    p.MoveSpeed=({1.2,0.8,1,1.5})[1+n//2%4]
    local row={seed=seed,room=room,speed=p.MoveSpeed,mutation=side==1 and "east" or "west",
        loadout="standard",shots=0,hits=0,damage=0,clear=true}
    return Pilot.new(cfg),p,r,side,row,n//8
end

local function bomb(x,y,hunter)
    local b=fakeEntity(E.ENTITY_BOMB,x,y)
    b.Size,b.FrameCount,b.IsFetus,b.RadiusMultiplier=16,0,false,1
    if hunter then b.Variant=BombVariant.BOMB_SUPERTROLL end
    b.ToBomb=function(self) return self end
    return b
end

local function contact(row,t,x,y,dx,dy,r)
    local f=max(0,min(1,-(x*dx+y*dy)/max(1e-8,dx*dx+dy*dy)))
    if (x+f*dx)^2+(y+f*dy)^2<r*r then row.damage,row.contact=1,row.contact or t end
end

-- From 3764 PQ9L t27758. Keep the same already-issued placement and
-- waypoint, including for controllers that now defer optional jobs.
function cases.evac(seed,trace)
    local ai,p,r,side,row,n=start(seed,"1.329",10)
    local function x(v) return 320+side*(v-320) end
    p.Position,p.Velocity,p.red,p.bombs=Vector(x(128),200),Vector(-2.6*side,-0.1),2,0
    r.clear=false
    for _,col in ipairs({2,3,6,7,8,11,12}) do r:put(col,1,G.GRID_ROCK,GridCollisionClass.COLLISION_SOLID) end
    move.refresh(r)
    local b=bomb(x(125),200)
    ai.mem.escape={x=x(240),y=200,i=side==1 and 35 or 39,started=0,untilTime=68,chain={{x=x(120),y=200}}}
    row.phase=({0,-6,-3,3,6,9})[n%6+1]
    local vx,vy=-4.5*side,n<6 and -3.9 or 3.9
    local shot=fakeEntity(E.ENTITY_PROJECTILE,x(259),200-vy*8.5)
    shot.Size,shot.Velocity,shot.SpawnerType=6,Vector(vx,vy),E.ENTITY_BABY_PLUM
    row.variant=vy<0 and "up" or "down"
    for t=1,40 do
        local k=t-15-row.phase
        local sx,sy=x(259)+vx*k,200+vy*(k-8.5)
        shot.Position=Vector(sx,sy)
        local visible=k>=-8 and move.free(r,sx,sy,0.1)
        world.time,r.frame,b.FrameCount=t,340+t,t
        world.entities=visible and {b,shot} or {b}
        local u,v=p.Position.X,p.Position.Y
        local c=ai:tick(Game(),p)
        move.step(p,c,r)
        if visible then contact(row,t,u-sx,v-sy,p.Position.X-u-vx,p.Position.Y-v-vy,p.Size+shot.Size) end
        if trace then print(t,c.action,u,v,sx,sy,row.contact) end
    end
    row.ticks=40
    row.gap=sqrt((p.Position.X-b.Position.X)^2+(p.Position.Y-200)^2)
    if row.gap<90 then row.damage,row.contact=row.damage+1,row.contact or 40 end
    row.clear=row.gap>=90
    return row
end

-- The recorded Jump sequence (Q8KR 04LW) is independent of the
-- controller's prediction. Test a second shooter and a free jump.
local offsets={0,2.3,5.7,10,15.3,21.3,28.1,35.5,43.5,52,61,70.4,80.2,90.3,100.8,109.2,115.4,120.4,124.4}
function cases.cohort(seed,trace)
    local ai,p,r,side,row,n=start(seed,"jump",8)
    r.clear=false
    local u=320-side*62
    local h=fakeEntity(E.ENTITY_COHORT,u,254)
    h.Size,h.HitPoints,h.TargetPosition=40,125,Vector(side*0.981,-0.196)
    h.GetSprite=function(self) return self end
    h.GetAnimation=function() return "Jump" end
    h.GetFrame=function(self) return self.frame end
    h.IsVulnerableEnemy=function(self) return self.frame>=22 end
    local foe=fakeEntity(E.ENTITY_HORF,320+side*84,400)
    p.Position,p.Velocity=Vector(u+side*161,215),Vector(-side*2.05,(n%3-1)*1.8)
    world.entities=n>=3 and {h,foe} or {h}
    row.variant=n>=3 and "mixed" or "single"
    for t,d in ipairs(offsets) do
        world.time,r.frame,h.frame=t,t+32,t+6
        h.EntityCollisionClass=h.frame<22 and EntityCollisionClass.ENTCOLL_NONE or 4
        h.Position=Vector(u+side*d,254-d*0.19)
        local v=t==1 and 1.1 or d-offsets[t-1]
        h.Velocity=Vector(side*v,-0.19*v)
        local c=ai:tick(Game(),p)
        local x,y=p.Position.X,p.Position.Y
        if h.frame>=22 then contact(row,t,x-h.Position.X,y-h.Position.Y,0,0,p.Size+h.Size) end
        if trace then print(t,c.action,x,y,d,row.contact) end
        move.step(p,c,r)
    end
    row.ticks=#offsets
    return row
end

-- 1.10017 after a clear. Approximate the orbiting body's positions from
-- the trace, including its zero reported velocity. The timer varies
-- independently of motion and is never passed to the controller.
function cases.chase(seed,trace)
    local ai,p,r,side,row,n=start(seed,"1.10017",6)
    row.phase=({71,53,62})[1+n%3]
    row.variant=({"orbit","alone","fast"})[1+n//3]
    p.Position,p.Velocity=Vector(320+side*29,350),Vector(2.4*side,-0.8)
    for _,x in ipairs({1,2,12,13}) do
        for _,y in ipairs({1,2,6,7}) do r:put(x,y,G.GRID_ROCK,GridCollisionClass.COLLISION_SOLID) end
    end
    move.refresh(r)
    local b=bomb(320,280,true)
    local fly=fakeEntity(E.ENTITY_ETERNALFLY,480,400)
    fly.CanShutDoors=function() return false end
    world.entities=row.variant=="alone" and {b} or {b,fly}
    for t=1,row.phase do
        world.time,r.frame,b.FrameCount=t,t+407,t-1
        local angle=t*0.047
        fly.Position=Vector(320+side*(173+76*math.sin(angle)),357+47*math.cos(angle))
        local c=ai:tick(Game(),p)
        local x,y=p.Position.X,p.Position.Y
        move.step(p,c,r)
        if world.entities[2] then
            contact(row,t,x-fly.Position.X,y-fly.Position.Y,p.Position.X-x,p.Position.Y-y,p.Size+fly.Size)
        end
        local dx,dy=p.Position.X-b.Position.X,p.Position.Y-b.Position.Y
        local drag=t<=20 and 0.8 or 1
        local scale=(row.variant=="fast" and 1.18 or 1)/max(1,sqrt(dx*dx+dy*dy))
        b.Position=Vector(b.Position.X+drag*b.Velocity.X,b.Position.Y+drag*b.Velocity.Y)
        b.Velocity=Vector(0.8*drag*b.Velocity.X+scale*dx,0.8*drag*b.Velocity.Y+scale*dy)
        row.gap=sqrt((p.Position.X-b.Position.X)^2+(p.Position.Y-b.Position.Y)^2)
        if trace then print(t,c.action,x,y,b.Position.X,b.Position.Y,row.gap) end
    end
    row.ticks=row.phase
    if row.gap<90 then row.damage,row.contact=row.damage+1,row.contact or row.ticks end
    return row
end

return cases
