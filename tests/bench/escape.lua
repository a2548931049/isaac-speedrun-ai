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

-- In C1W8 NLWM, at t9532, running into a pursuer reversed its
-- velocity. The centres stayed ~24 units apart for the next 40 ticks.
-- Once separated, resolve contact instead of permitting a pass through.
-- A chest may spawn overlapping Isaac, so wait for the first separation.
local function push(p,b,r,row)
    local x,y=b.Position.X-p.Position.X,b.Position.Y-p.Position.Y
    local gap=sqrt(x*x+y*y)
    if gap>27 then b.separated=true end
    if b.separated and gap<24 then
        local dx,dy=x/max(0.01,gap),y/max(0.01,gap)
        local bx,by=p.Position.X+24*dx,p.Position.Y+24*dy
        if move.free(r,bx,by,16) then b.Position=Vector(bx,by) end
        local v=b.Velocity
        local impulse=max(0,(2*p.Velocity.X-v.X)*dx+(2*p.Velocity.Y-v.Y)*dy)
        b.Velocity=Vector(v.X+dx*impulse,v.Y+dy*impulse)
        row.pushes=(row.pushes or 0)+1
        gap=sqrt((p.Position.X-b.Position.X)^2+(p.Position.Y-b.Position.Y)^2)
    end
    return gap
end

-- FABW EVVQ: two Super Troll Bombs already present on entry, rocks
-- interrupting both long walls. The pilot never sees the expiry tick.
function cases.pincer(seed,trace)
    local ai,p,r,side,row,n=start(seed,"1.767",2)
    p.Position=Vector(320-240*side,280)
    r.clear=false
    for _,y in ipairs({1,7}) do
        for _,x in ipairs({1,5,6,7,8,9,13}) do r:put(x,y,G.GRID_ROCK,GridCollisionClass.COLLISION_OBJECT) end
    end
    r:put(7-side,2,G.GRID_ROCK,GridCollisionClass.COLLISION_OBJECT)
    r:put(7+side,6,G.GRID_ROCK,GridCollisionClass.COLLISION_OBJECT)
    move.refresh(r)
    row.phase=({74,61,84})[1+n%3]
    local accel=({1.0,0.9,1.12})[1+n//3%3]
    local bombs={bomb(320,200,true),bomb(320,360,true)}
    for j,h in ipairs(bombs) do
        h.InitSeed=100+j
        h.Velocity=Vector(-1.1*side,j==1 and 0.4 or -0.4)
    end
    world.entities=bombs
    for t=1,row.phase do
        world.time,r.frame=t,t
        for _,h in ipairs(bombs) do h.FrameCount=t end
        local c=ai:tick(Game(),p)
        move.step(p,c,r)
        row.gap=math.huge
        for _,h in ipairs(bombs) do
            local x,y=h.Position.X,h.Position.Y
            local dx,dy=p.Position.X-x,p.Position.Y-y
            local scale=accel/max(1,sqrt(dx*dx+dy*dy))
            local drag=t<20 and 0.8 or 1
            local vx,vy=h.Velocity.X*drag,h.Velocity.Y*drag
            if move.free(r,x+vx,y,16) then x=x+vx else vx=-vx*0.3 end
            if move.free(r,x,y+vy,16) then y=y+vy else vy=-vy*0.3 end
            h.Position=Vector(x,y)
            h.Velocity=Vector(vx*0.8+dx*scale,vy*0.8+dy*scale)
            row.gap=min(row.gap,push(p,h,r,row))
        end
        if trace then print(t,c.action,p.Position.X,p.Position.Y,row.gap) end
    end
    row.ticks=row.phase
    if row.gap<90 then row.contact,row.damage=row.phase,1 end
    return row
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

-- A single bomb from a chest has almost no initial separation. The
-- open horizontal aisle is deliberately much longer than the vertical.
-- Vary the direction, approach, speed, pursuit strength and expiry.
function cases.chest(seed,trace)
    local ai,p,r,side,row,n=start(seed,"1.49",1)
    -- Seeds 385..768 reserve different speeds, start positions, closing
    -- rates and expiry times from the 384 cases used for tuning.
    local holdout=n>=48
    if holdout then
        p.MoveSpeed=({1.32,0.75,0.93,1.65})[1+(seed-1)//2%4]
        row.speed=p.MoveSpeed
    end
    local vertical=n//12%2==1
    local pits=n//24%2==1
    local function orient(x,y)
        if vertical then return y,x end
        return x,y
    end
    if vertical then r.w,r.h=9,15 end
    function r:IsPositionInRoom(v)
        return v.X>40 and v.X<40*self.w and v.Y>120 and v.Y<80+40*self.h
    end
    local function pos(x,y)
        local dx,dy=orient(x,y)
        return Vector(40+20*(r.w-1)+dx,120+20*(r.h-1)+dy)
    end
    p.Position,p.Velocity=pos(-1.2*side,-4.4),Vector(orient(0.05*side,0.17))
    if pits then
        p.Position,p.Velocity=pos(4*side,3.3),Vector(orient(0.7*side,0.1))
        row.room="1.1265"
    end
    if holdout then p.Position=pits and pos(7*side,-2) or pos(-3*side,3) end
    r.clear=true
    local spikes={}
    for _,j in ipairs({-1,1}) do
        for _,k in ipairs({-1,1}) do
            local layout=pits and {{1,1},{2,1},{4,1}} or {{5,3},{6,2},{4,2},{5,1},{3,1}}
            for _,cell in ipairs(layout) do
                local x,y=orient(cell[1]*j,cell[2]*k)
                local col,line=(r.w-1)//2+x,(r.h-1)//2+y
                if pits and cell[1]==4 then
                    r:put(col,line,G.GRID_SPIKES,0)
                    spikes[#spikes+1]=r:GetGridPosition(col+line*r.w)
                elseif pits then r:put(col,line,G.GRID_PIT,GridCollisionClass.COLLISION_PIT)
                else r:put(col,line,G.GRID_ROCK,GridCollisionClass.COLLISION_OBJECT) end
            end
        end
    end
    move.refresh(r)
    local startBomb=pos(pits and -7*side or side,pits and 4 or 0)
    local b=bomb(startBomb.X,startBomb.Y,true)
    world.entities={b}
    row.phase=({51,59,69,75})[n%4+1]
    local accel=({1,0.90,1.08})[n//4%3+1]
    if holdout then
        row.phase=({48,55,66,79})[n%4+1]
        accel=({0.96,0.86,1.11})[n//4%3+1]
    end
    row.mutation=vertical and "vertical" or "horizontal"
    for t=1,row.phase do
        world.time,r.frame,b.FrameCount=t,t+219,t-1
        local c=ai:tick(Game(),p)
        move.step(p,c,r)
        local dx,dy=p.Position.X-b.Position.X,p.Position.Y-b.Position.Y
        local scale=accel/max(1,sqrt(dx*dx+dy*dy))
        local drag=t<=20 and 0.8 or 1
        local x,y=b.Position.X,b.Position.Y
        local vx,vy=drag*b.Velocity.X,drag*b.Velocity.Y
        if move.free(r,x+vx,y,16) then x=x+vx else vx=-vx*0.3 end
        if move.free(r,x,y+vy,16) then y=y+vy else vy=-vy*0.3 end
        b.Position,b.Velocity=Vector(x,y),Vector(vx*0.8+dx*scale,vy*0.8+dy*scale)
        row.gap=push(p,b,r,row)
        for _,spike in ipairs(spikes) do
            if (spike.X-p.Position.X)^2+(spike.Y-p.Position.Y)^2<28^2 then
                row.damage,row.contact=1,row.contact or t
            end
        end
        if trace then print(t,p.Position.X,p.Position.Y,c.action,x,y,row.gap) end
    end
    row.ticks=row.phase
    if row.gap<90 then row.damage,row.contact=1,row.contact or row.phase end
    return row
end

-- A pickup beyond floor spikes while a last shot crosses the route.
-- Positions and velocities are from four post-clear observations. Mirrors,
-- speed and projectile offset vary independently. Replan after each move.
local approach={
    {254.98,195.73,0,-0.06,163.85,210.19},
    {256.11,198.26,0.67,1.60,176.01,220.58},
    {261.10,218.08,0.77,3.24,200.33,241.38},
    {265.01,231.50,1.24,3.53,212.49,251.78},
}
function cases.detour(seed,trace)
    local ai,p,r,side,row,n=start(seed,"pickup",3)
    local flip=n//8%2==0 and 1 or -1
    local phase=1+n//16%4
    local shift=(n//64%3-1)*5
    local pos=approach[phase]
    local function at(x,y) return Vector(320+side*(x-320),280+flip*(y-280)) end
    p.Position,p.Velocity=at(pos[1],pos[2]),Vector(side*pos[3],flip*pos[4])
    p.keys,p.MoveSpeed=2,({1,0.8,1.25,1.5})[1+n//2%4]
    row.speed,row.phase,row.drift=p.MoveSpeed,phase,shift
    r:put(7,4,G.GRID_SPIKES,GridCollisionClass.COLLISION_NONE,0)
    local key=fakeEntity(E.ENTITY_PICKUP,320,280+flip*40)
    key.Variant,key.SubType,key.Size=PickupVariant.PICKUP_KEY,1,10
    local shot=fakeEntity(E.ENTITY_PROJECTILE,0,0)
    shot.Position,shot.Velocity,shot.Size=at(pos[5],pos[6]+shift),Vector(side*6.08,flip*5.2),5
    shot.InitSeed,shot.ProjectileFlags=334,0
    move.refresh(r)
    row.clear,row.gap=false,math.huge
    for t=1,90 do
        world.time,r.frame,shot.FrameCount=t,t+258,t
        local q=shot.Position
        local active=move.free(r,q.X,q.Y,0.1)
        world.entities=active and {key,shot} or {key}
        local c=ai:tick(Game(),p)
        local x,y=p.Position.X,p.Position.Y
        move.step(p,c,r)
        local u,v=p.Position.X,p.Position.Y
        -- Floor spikes are traversable. Test the actual centre against
        -- the 40 x 40 cell, independently of the planner's radial cost.
        local gap=max(math.abs(u-320),math.abs(v-280))-20
        row.gap=min(row.gap,gap)
        if gap<0 then row.damage,row.contact,row.spike=1,row.contact or t,true end
        if active then
            local dx,dy=u-x-shot.Velocity.X,v-y-shot.Velocity.Y
            local rx,ry=x-q.X,y-q.Y
            local k=min(1,max(0,-(rx*dx+ry*dy)/max(1e-9,dx*dx+dy*dy)))
            if (rx+k*dx)^2+(ry+k*dy)^2<(p.Size+shot.Size)^2 then
                row.damage,row.contact,row.projectile=1,row.contact or t,true
            end
        end
        shot.Position=Vector(q.X+shot.Velocity.X,q.Y+shot.Velocity.Y)
        if trace then print(t,x,y,c.action,c.mx,c.my,gap,row.contact) end
        row.ticks=t
        if (u-key.Position.X)^2+(v-key.Position.Y)^2<=(p.Size+key.Size)^2 then
            row.clear=true
            return row
        end
    end
    row.timeout=true
    return row
end

return cases
