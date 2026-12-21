-- Measure separation only. The time and radius of a death burst are unknown.
-- Enemy steering uses the simulated player. No future motion reaches Pilot.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local min,max,sqrt,sin,cos=math.min,math.max,math.sqrt,math.sin,math.cos

return function(seed,partition)
    local state=seed*7919+137
    local function rand()
        state=state*48271%2147483647
        return state/2147483647
    end
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    local sx,sy=seed%2==0 and 1 or -1, seed//2%2==0 and 1 or -1
    local x,y=455+100*rand(),194+78*rand()
    local dist,a=100+60*rand(),rand()*1.25-1
    local pace,turn=3.5+3*rand(),0.08+0.32*rand()
    local speed=0.8+0.5*rand()
    local vx,vy=rand()*4-0.5,rand()*5-2.5
    local heading=a+rand()-0.5
    local mode=seed%3
    if partition then
        -- 1.494: approach a divider with a narrow gap occupied by fire.
        -- Keep full rotations and both types of pursuing turn as controls.
        x,y=343+rand()*125,302+rand()*84
        dist,a=95+rand()*70,rand()*1.23
        pace,turn=5.1+rand()*1.1,0.2+rand()*0.45
        vx,vy=rand()*2.5+0.6,rand()*4-3
        heading=a+rand()*0.6-0.3
    end
    p.Position,p.Velocity=Vector(320+sx*(x-320),280+sy*(y-280)),Vector(sx*vx,sy*vy)
    p.FireDelay,p.MoveSpeed=0,speed
    local e=fakeEntity(EntityType.ENTITY_MULLIGAN,p.Position.X-sx*dist*cos(a),p.Position.Y-sy*dist*sin(a))
    e.Variant,e.CollisionDamage,e.Size,e.InitSeed,e.HitPoints=2,0,13,101,13
    r.clear,r.blocks=false,{}
    assert(move.free(r,e.Position.X,e.Position.Y,e.Size))
    world.p,world.room,world.level,world.entities,world.paused=p,r,l,{e},false
    if partition then
        for j=-3,3 do
            if j~=0 then r:put(7+sx*6,4+j,GridEntityType.GRID_ROCK,GridCollisionClass.COLLISION_SOLID) end
        end
        for _,j in ipairs({-3,3}) do
            r:put(7+sx*5,4+j,GridEntityType.GRID_TNT,GridCollisionClass.COLLISION_SOLID)
        end
        move.refresh(r)
        local fire=fakeEntity(EntityType.ENTITY_FIREPLACE,320+sx*240,280)
        fire.Size,fire.CanShutDoors,fire.IsActiveEnemy=13,function() return false end,function() return false end
        world.entities[2]=fire
        assert(move.free(r,p.Position.X,p.Position.Y,p.Size))
    end
    local ai=Pilot.new(cfg)
    local nearest,shots,below,finish=math.huge,0,0
    local fireGap=math.huge
    local dx,dy=sx*pace*cos(heading),sy*pace*sin(heading)
    for t=1,36 do
        world.time,r.frame,e.FrameCount=t,t+30,t+30
        local u,v=e.Position.X,e.Position.Y
        local x0,y0=p.Position.X,p.Position.Y
        local rx,ry=x0-u,y0-v
        if mode==0 then
            -- Bounded rotation at a constant cruising speed.
            local delta=math.atan(sy*ry,sx*rx)-heading
            heading=heading+max(-turn,min(turn,math.atan(sin(delta),cos(delta))))
            dx,dy=sx*pace*cos(heading),sy*pace*sin(heading)
        elseif mode==1 then
            -- Momentum and acceleration towards the last observed player.
            local k=pace/max(1,sqrt(rx*rx+ry*ry))
            dx,dy=dx+turn*(rx*k-dx),dy+turn*(ry*k-dy)
        end
        -- Mode 2 is the control without pursuit. Stop at a wall.
        if not move.free(r,u+dx,v,e.Size) then dx=0 end
        if not move.free(r,u+dx,v+dy,e.Size) then dy=0 end
        e.Velocity=Vector(dx,dy)
        local c=ai:tick(Game(),p)
        if p.FireDelay<=0 and ((c.sx or 0)~=0 or (c.sy or 0)~=0) then
            shots,p.FireDelay=shots+1,p.MaxFireDelay+1
        end
        p.FireDelay=max(0,p.FireDelay-1)
        move.step(p,c,r)
        if partition then
            local x,y=p.Position.X-320-sx*240,p.Position.Y-280
            fireGap=min(fireGap,sqrt(x*x+y*y)-p.Size-15)
        end
        e.Position=Vector(u+dx,v+dy)
        local bx,by=p.Position.X-x0-dx,p.Position.Y-y0-dy
        local k=max(0,min(1,-(rx*bx+ry*by)/max(1e-9,bx*bx+by*by)))
        local distance=sqrt((rx+k*bx)^2+(ry+k*by)^2)
        nearest=min(nearest,distance)
        if distance<93 then below=below+1 end
        finish=sqrt((rx+bx)^2+(ry+by)^2)
    end
    return {seed=seed,mode=mode,nearest=nearest,finish=finish,below=below,shots=shots,
        fireGap=partition and fireGap or nil}
end
