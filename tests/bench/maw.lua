-- Synthetic volleys around the 5.5032 / 5.5034 firing patterns.
-- Generate the world independently of Forecast. Neither the future
-- positions nor the scoring radius are passed to the controller.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local sin,cos,pi,sqrt,min,max=math.sin,math.cos,math.pi,math.sqrt,math.min,math.max
local function flags(self,flag) return self.ProjectileFlags & flag~=0 end

return function(seed,trace,scene)
    local fast,reverse,pair=scene=="maw-fast",scene=="maw-reverse",scene=="maw-pair"
    local spiral=scene~="maw-wave"
    local n=seed-1
    local state=seed*7919+137
    local function rand()
        state=state*48271%2147483647
        return state/2147483647
    end
    local p,r,l,ai=fakePlayer(),fakeRoom(),fakeLevel(),Pilot.new(cfg)
    local sign=n%2==0 and 1 or -1
    local cx,cy=320,280-sign*60
    if fast then cy=280-sign*117.5
    elseif reverse or pair then cy=280 end
    local drift=rand()*5-2.5
    p.Position,p.Velocity=Vector(240+160*rand(),280+sign*(35+85*rand())),Vector(drift,rand()*4-2)
    if fast or reverse or pair then
        local initial=math.atan(sign*(20+rand()*115),rand()*340-170)
        local radius=70+rand()*(fast and 170 or 110)
        p.Position=Vector(cx+radius*cos(initial),min(400,max(160,cy+radius*sin(initial))))
    end
    p.MoveSpeed,p.FireDelay=({0.8,1,1.2})[1+n//2%3],n//6%11
    l.stage,r.kind,r.clear,r.blocks=3,RoomType.ROOM_BOSS,false,{}
    local maw=fakeEntity(EntityType.ENTITY_MEGA_MAW,cx,cy)
    maw.Size,maw.IsBoss,maw.HitPoints=33,function() return true end,250
    local bodies={maw}
    world.p,world.room,world.level,world.paused,world.entities=p,r,l,false,bodies
    local angle=math.atan(p.Position.Y-cy,p.Position.X-cx)+(rand()-0.5)*pi/5
    local turns={}
    for i=0,pair and 9 or spiral and 8 or 27 do
        local inner=pair and i>=5
        local speed=fast and 15 or inner and 7.35 or spiral and 10.5 or 4+i//4
        local theta=angle+(pair and (i%5)*2*pi/5 or spiral and i*2*pi/9 or (i%4-1.5)*pi/5)
        local e=fakeEntity(EntityType.ENTITY_PROJECTILE,cx,cy)
        e.InitSeed,e.SpawnerType,e.FrameCount=i+101,maw.Type,0
        e.Size,e.Variant=spiral and not fast and 10 or 5,spiral and not fast and 2 or 0
        local ccw=inner or reverse or (fast and n//2%2==0)
        e.ProjectileFlags=fast and (ccw and 12288 or 10240) or inner and 14464
            or reverse and 12416 or spiral and 10368 or 4202496
        e.HasProjectileFlags=flags
        turns[i+2]={speed=speed,direction=ccw and -1 or 1}
        e.Velocity=Vector(cos(theta)*speed,sin(theta)*speed)
        bodies[#bodies+1]=e
    end
    local gap,contact,shots=math.huge,nil,0
    local limit=spiral and 28 or 40
    for t=1,limit do
        world.time,r.frame=t,t+120
        local c=ai:tick(Game(),p)
        if p.FireDelay<1 and ((c.sx or 0)~=0 or (c.sy or 0)~=0) then
            shots,p.FireDelay=shots+1,p.MaxFireDelay+1
        end
        p.FireDelay=max(0,p.FireDelay-1)
        local px,py=p.Position.X,p.Position.Y
        move.step(p,c,r)
        for j,e in ipairs(bodies) do
            local x,y=e.Position.X,e.Position.Y
            local dx,dy=e.Velocity.X,e.Velocity.Y
            if j>1 then
                e.FrameCount=t
                if spiral then
                    local theta=math.atan(y+dy-cy,x+dx-cx)+turns[j].direction*math.atan(2)
                    e.Velocity=Vector(cos(theta)*turns[j].speed,sin(theta)*turns[j].speed)
                else
                    local k=t+2*((j-2)//4)
                    local swing=(3+0.04*k)*sin(pi/2+k*pi/15)
                    local theta=math.atan(dy,dx)-pi/2
                    dx,dy=dx+swing*cos(theta),dy+swing*sin(theta)
                end
                e.Position=Vector(x+dx,y+dy)
            end
            -- Continuous relative closest approach in the simulation.
            local u,v=px-x,py-y
            local a,b=p.Position.X-px-dx,p.Position.Y-py-dy
            local f=max(0,min(1,-(u*a+v*b)/max(1e-9,a*a+b*b)))
            gap=min(gap,sqrt((u+f*a)^2+(v+f*b)^2)-p.Size-e.Size)
        end
        if gap<0 then contact=contact or t end
        if trace then print(t,p.Position.X,p.Position.Y,c.action,gap) end
    end
    return {seed=seed,room=spiral and not fast and "5.5034" or "5.5032",speed=p.MoveSpeed,drift=drift,
        phase=angle,ticks=limit,clear=true,damage=contact and 1 or 0,contact=contact,
        gap=gap,shots=shots,hits=0}
end
