-- Reproduce a fixed-spike bypass with four moving blocks. Their paths
-- are generated independently of Patrol. Spikes do not block movement.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local G=GridEntityType
local min,max,sqrt=math.min,math.max,math.sqrt
local corners={{80,160},{80,400},{560,400},{560,160}}
local function at(i,k)
    k=k%200
    while true do
        local a,b=corners[i],corners[i%4+1]
        local time=a[1]==b[1] and 34 or 66
        if k<time then
            local d=min(1,7.5*(k-1.5*(1-0.6^k))/(time==34 and 240 or 480))
            return Vector(a[1]+(b[1]-a[1])*d,a[2]+(b[2]-a[2])*d)
        end
        k,i=k-time,i%4+1
    end
end
local function gap(x,y,u,v)
    local dx,dy=u-x,v-y
    local k=min(1,max(0,-(x*dx+y*dy)/max(1e-7,dx*dx+dy*dy)))
    return sqrt((x+k*dx)^2+(y+k*dy)^2)
end
local function no() return false end
return function(seed,trace)
    local n=seed-1
    local speed=({1,0.85,1.15,1.3})[1+n//2%4]
    local phase=n//8%30
    local reverse=n%2==1
    local ai,p,r,l=Pilot.new(cfg),fakePlayer(),fakeRoom(),fakeLevel()
    local traps,points={},{}
    p.Position,p.MoveSpeed=Vector(320,reverse and 160 or 400),speed
    for j=3,5 do
        for i=3,11 do r:put(i,j,G.GRID_ROCK,GridCollisionClass.COLLISION_SOLID) end
    end
    for _,i in ipairs({4,5,9,10}) do
        for _,j in ipairs({2,6}) do
            r:put(i,j,G.GRID_SPIKES,0,0)
            points[#points+1]=r:GetGridPosition(i+j*r.w)
        end
    end
    move.refresh(r)
    l.stage=2
    l:add(83,1,RoomType.ROOM_BOSS,false)
    local side=reverse and 2 or 0
    r:door(side,83,RoomType.ROOM_BOSS,false)
    local goal=reverse and 560 or 80
    for i=1,4 do
        local e=fakeEntity(EntityType.ENTITY_WALL_HUGGER,0,0)
        e.CanShutDoors,e.IsVulnerableEnemy,e.Size,e.InitSeed=no,no,16,i+40
        traps[i]=e
    end
    world.p,world.room,world.level,world.entities,world.paused=p,r,l,traps,false
    local out={seed=seed,room="fixed-patrol",phase=phase,speed=speed,variant=side,
        ticks=0,damage=0,clear=false,shots=0,hits=0,spikeGap=math.huge,blockGap=math.huge}
    for t=1,190 do
        local k=phase+t-1
        world.time,r.frame=t,t
        for i,e in ipairs(traps) do
            local b,a=at(i,k),at(i,max(0,k-1))
            e.Position,e.Velocity=b,Vector(b.X-a.X,b.Y-a.Y)
        end
        local x,y=p.Position.X,p.Position.Y
        local cmd=ai:tick(Game(),p)
        move.step(p,cmd,r)
        local u,v=p.Position.X,p.Position.Y
        for _,z in ipairs(points) do
            out.spikeGap=min(out.spikeGap,gap(x-z.X,y-z.Y,u-z.X,v-z.Y)-18)
        end
        for i,e in ipairs(traps) do
            local z,w=e.Position,at(i,k+1)
            out.blockGap=min(out.blockGap,gap(x-z.X,y-z.Y,u-w.X,v-w.Y)-e.Size-p.Size)
        end
        out.ticks,out.gap=t,min(out.blockGap,out.spikeGap)
        if out.gap<0 then out.damage,out.contact=1,out.contact or t end
        if trace then print(t,u,v,cmd.action,out.spikeGap,out.blockGap) end
        if (u-goal)^2+(v-280)^2<24^2 then out.clear=true break end
    end
    out.timeout=not out.clear
    return out
end
