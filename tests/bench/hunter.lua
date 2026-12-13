-- Synthetic chasing hazard at a plate, varied headings, speeds and timers.
-- The blast is scored at its expiry. The pilot never receives the timer.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local max,min,sqrt,abs=math.max,math.min,math.sqrt,math.abs
return function(seed,trace)
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    local ai=Pilot.new(cfg)
    local dir=seed%2==0 and 1 or -1
    local speed=({0.8,1,1.3})[1+(seed-1)//2%3]
    local n=1+(seed-1)//6%2
    local duration=({53,67,76,89})[1+(seed-1)//12%4]
    local drift=({0.83,0.87,0.89})[1+(seed-1)//48%3]
    world.p,world.room,world.level,world.entities=p,r,l,{}
    p.MoveSpeed,p.Position=speed,Vector(320+240*dir,280)
    r.clear=false
    r:put(7,4,GridEntityType.GRID_PRESSURE_PLATE,0,0)
    for i=1,n do
        local h=fakeEntity(EntityType.ENTITY_BOMB,320,200+160*(i-1))
        h.Variant,h.FrameCount,h.IsFetus,h.RadiusMultiplier=BombVariant.BOMB_SUPERTROLL,0,false,1
        h.ToBomb=function(self) return self end
        world.entities[i]=h
    end
    local gap=999
    for t=1,200 do
        world.time=t
        local c=ai:tick(Game(),p)
        local x,y,v=p.Position.X,p.Position.Y,p.Velocity
        local mx,my=c.mx or 0,c.my or 0
        local k=0.98*speed+0.155*(mx*v.X+my*v.Y)
        local drag=mx==0 and my==0 and 0.775 or 0.62
        local vx,vy=drag*v.X+mx*k,drag*v.Y+my*k
        x,y=x+1.456*v.X+0.544*vx,y+1.456*v.Y+0.544*vy
        if x<70 or x>570 then x,vx=min(570,max(70,x)),0 end
        if y<150 or y>410 then y,vy=min(410,max(150,y)),0 end
        p.Position,p.Velocity=Vector(x,y),Vector(vx,vy)
        for _,h in ipairs(world.entities) do
            local bx,by=h.Position.X,h.Position.Y
            local dx,dy=x-bx,y-by
            local d=max(1,sqrt(dx*dx+dy*dy))
            local kx,ky=h.Velocity.X*drift+0.91*dx/d,h.Velocity.Y*drift+0.91*dy/d
            h.Position,h.Velocity=Vector(bx+kx,by+ky),Vector(kx,ky)
            h.FrameCount=t
            if t==duration then gap=min(gap,sqrt((x-bx-kx)^2+(y-by-ky)^2)) end
        end
        if trace then print(t,math.floor(x),math.floor(y),c.action,gap) end
        if t==duration then world.entities={} end
        if t>duration and (x-320)^2+(y-280)^2<15^2 then return t,gap,speed,n,duration,drift end
    end
    return 0,gap,speed,n,duration,drift
end
