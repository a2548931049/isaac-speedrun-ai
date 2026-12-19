-- YAEN XV27, t10680. The harness applies the impulse after the first
-- disappearance. No expiry, target path or future velocity reaches Pilot.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local sin,cos,sqrt,min,max=math.sin,math.cos,math.sqrt,math.min,math.max

return function(seed,trace,push)
    local n=seed-1
    local sx,sy=n%2==0 and 1 or -1,n//2%2==0 and 1 or -1
    local speed=({1,0.8,1.25})[1+n//4%3]
    local delay=({8,5,11})[1+n//12%3]
    local travel=({11,8,14})[1+n//36%3]
    local angle=({0,-0.24,0.24})[1+n//108%3]
    local seek=n//324%2==1
    local state=seed*7919+137
    local function rand()
        state=state*48271%2147483647
        return state/2147483647
    end
    local drift,force=0,14.5
    if n>=2304 then
        -- High inertia: start closer, heading towards a mixed group.
        speed,delay,travel=0.75+0.5*rand(),2+math.floor(rand()*7),9+math.floor(rand()*13)
        angle,drift,force=0.8*rand()-0.4,90*rand()+5,12+6*rand()
        seek=true
    elseif n>=648 then
        speed,delay,travel=0.8+0.55*rand(),4+math.floor(rand()*10),7+math.floor(rand()*10)
        angle,drift,force=0.8*rand()-0.4,80*rand()-40,11+6*rand()
        seek=n//2%2==1
    end
    local function at(x,y) return Vector(320+sx*(x-320),280+sy*(y-280)) end
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    r.clear,r.blocks,l.stage=true,{},4
    local sign=n>=2304 and -1 or 1
    p.Position,p.Velocity,p.MoveSpeed=at(293+drift,378),Vector(-2.8*sx*sign,2*sy*sign),speed
    local loot=fakeEntity(EntityType.ENTITY_PICKUP,320,280)
    loot.Variant,loot.SubType=PickupVariant.PICKUP_KEY,1
    local bombs={}
    local function spawn(x,y,index)
        local b=fakeEntity(EntityType.ENTITY_BOMB,0,0)
        b.Position,b.InitSeed,b.Size,b.RadiusMultiplier=at(x,y),100+index,16,1
        b.Variant=seek and index==2 and BombVariant.BOMB_SUPERTROLL or BombVariant.BOMB_TROLL
        b.ToBomb=function(self) return self end
        b.IsFetus=false
        bombs[index]=b
    end
    spawn(460,403,1)
    spawn(424,381,2)
    spawn(414,351,3)
    local ai=Pilot.new(cfg)
    ai.mem.clearAt,ai.mem.wasFighting=1,false
    world.p,world.room,world.level,world.entities,world.paused=p,r,l,{},false
    local gap,contact,got=math.huge,nil,false
    local function check(t,b)
        local d=sqrt((b.Position.X-p.Position.X)^2+(b.Position.Y-p.Position.Y)^2)-90
        gap=min(gap,d)
        if d<0 and not contact then contact=t end
    end
    -- Check the moving bodies independently of the scheduled blasts.
    -- Vary the response to overlap only in the optional stress test.
    local closest,bumps=math.huge,0
    local function update(b,tracking,px,py)
        local x,y,vx,vy=b.Position.X,b.Position.Y,b.Velocity.X,b.Velocity.Y
        if move.free(r,x+vx,y,16) then x=x+vx else vx=0 end
        if move.free(r,x,y+vy,16) then y=y+vy else vy=0 end
        if tracking then
            local dx,dy=px-b.Position.X,py-b.Position.Y
            local rx,ry=p.Position.X-x,p.Position.Y-y
            local ux,uy=rx-dx,ry-dy
            local f=min(1,max(0,-(dx*ux+dy*uy)/max(1e-9,ux*ux+uy*uy)))
            local d=sqrt((dx+f*ux)^2+(dy+f*uy)^2)
            closest=min(closest,d)
            if d<p.Size+b.Size then
                bumps=bumps+1
                if push then
                    -- Inelastic normal response to an approaching player.
                    -- No extra acceleration if the two are already separating.
                    local k=max(1,sqrt(rx*rx+ry*ry))
                    local impulse=max(0,-(rx*ux+ry*uy)/k)
                    vx,vy=vx-impulse*rx/k,vy-impulse*ry/k
                end
            end
        end
        b.Position=Vector(x,y)
        if tracking then
            local dx,dy=p.Position.X-x,p.Position.Y-y
            local k=1/max(1,sqrt(dx*dx+dy*dy))
            b.Velocity=Vector(vx*0.8+dx*k,vy*0.8+dy*k)
        else b.Velocity=Vector(vx*0.94,vy*0.94) end
    end
    local last=delay+travel+4
    local t,early,first,second=0
    while t<last+100 do
        t=t+1
        world.time,r.frame=t+40,t+200
        world.entities=got and {} or {loot}
        for i,b in ipairs(bombs) do
            if t<=({delay,delay+travel,last})[i] then
                b.FrameCount=37+t-4*(i-1)
                world.entities[#world.entities+1]=b
            end
        end
        local c=ai:tick(Game(),p)
        local px,py=p.Position.X,p.Position.Y
        move.step(p,c,r)
        if (p.Position.X-320)^2+(p.Position.Y-280)^2<18^2 then got=true end
        if seek and t<=delay then update(bombs[2],true,px,py) end
        if t==delay then
            local a=bombs[1].Position
            check(t,bombs[1])
            first=gap
            for i=2,3 do
                local b=bombs[i]
                local x,y=b.Position.X-a.X,b.Position.Y-a.Y
                local d=max(1,sqrt(x*x+y*y))
                if d<=100 then
                    local theta=angle*sx*sy
                    b.Velocity=Vector(force*(x*cos(theta)-y*sin(theta))/d,force*(x*sin(theta)+y*cos(theta))/d)
                end
            end
        elseif t>delay and t<=last then
            for i=2,3 do
                local stop=i==2 and delay+travel or last
                if t<=stop then update(bombs[i],seek and i==2,px,py) end
                if t==stop then check(t,bombs[i]) end
            end
        end
        if seek and (t==delay+travel-4 or t==delay+travel) then
            local b=bombs[2].Position
            local d=sqrt((p.Position.X-b.X)^2+(p.Position.Y-b.Y)^2)-90
            if t==delay+travel then second=d else early=d end
        end
        if type(trace)=="table" and t<=last then
            -- Optional post-step diagnostic. Never feed it back into Pilot.
            local x,y=p.Position.X,p.Position.Y
            local h=bombs[2].Position
            local i=t==delay and 1 or t==delay+travel and 2 or t==last and 3
            local a=i and bombs[i].Position
            trace[t]={frame=t,x=x,y=y,mx=c.mx,my=c.my,hx=h.X,hy=h.Y,
                distance=sqrt((x-h.X)^2+(y-h.Y)^2),blast=i,
                separation=a and sqrt((x-a.X)^2+(y-a.Y)^2)}
        elseif trace==true then print(t,p.Position.X,p.Position.Y,c.action,gap) end
        if got and t>=last then break end
    end
    return {seed=seed,ticks=t,speed=speed,room=seek and "mixed" or "troll",phase=delay,drift=drift,
        first=first,second=second,early=early,body=seek and closest or nil,bumps=bumps,
        gap=gap,contact=contact,damage=contact and 1 or 0,clear=got,hits=0,shots=0}
end
