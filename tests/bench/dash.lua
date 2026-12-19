-- YAEN 55.1. Vary the approach to a wall and the obstacles along it.
-- No known blast radius. Score swept body/fire contacts separately from
-- the final centre distance. Pilot never sees the end of the window.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local min,max,sqrt=math.min,math.max,math.sqrt

return function(seed,trace)
    local n=seed-1
    local state=seed*7919+137
    local function rand()
        state=state*48271%2147483647
        return state/2147483647
    end
    local vertical=n%2==1
    local sx,sy=n//2%2==0 and 1 or -1,n//4%2==0 and 1 or -1
    local function vector(u,v)
        if vertical then u,v=v,u end
        return Vector(sx*u,sy*v)
    end
    local function at(u,v)
        local d=vector(u,v)
        return Vector(320+d.X,280+d.Y)
    end
    local wall=vertical and 140 or 260
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    r.clear,r.blocks=false,{}
    p.Position,p.Velocity=at(wall-11-42*rand(),28*rand()-14),vector(5*rand()-2,4*rand()-2)
    p.MoveSpeed,p.FireDelay=0.8+0.5*rand(),0
    local e=fakeEntity(EntityType.ENTITY_LEECH,0,0)
    e.Variant,e.InitSeed,e.Size=1,101,13
    local speed,accel=3+5*rand(),0.65+0.45*rand()
    local endAt=wall-22-42*rand()
    local u=endAt-105-92*rand()
    e.Position=at(u,0)
    local mode=n//8%3
    local entities={e}
    for i=1,mode do
        local fire=fakeEntity(EntityType.ENTITY_FIREPLACE,0,0)
        fire.InitSeed,fire.Size=101+i,15
        fire.Position=at(wall-18-25*rand(),(i==1 and 1 or -1)*(80+40*rand()))
        entities[#entities+1]=fire
    end
    world.p,world.room,world.level,world.paused,world.entities=p,r,l,false,entities
    local ai=Pilot.new(cfg)
    local t,shots,gap,contact=0,0,math.huge,nil
    -- Shadow tears use the same release model as the combat suite. They
    -- do not change the trajectory, the health schedule or the end time.
    local tears,hits={},0
    while u<endAt do
        t=t+1
        world.time,r.frame,e.FrameCount=t,t+30,t+30
        e.HitPoints,e.Velocity=max(1,21-1.1*t),vector(speed,0)
        local x,y=p.Position.X,p.Position.Y
        local c=ai:tick(Game(),p)
        local old=p.Velocity
        move.step(p,c,r)
        if p.FireDelay<=0 and ((c.sx or 0)~=0 or (c.sy or 0)~=0) then
            shots,p.FireDelay=shots+1,p.MaxFireDelay+1
            local dx,dy=0.54*old.X+0.66*p.Velocity.X,0.54*old.Y+0.66*p.Velocity.Y
            if c.sx*dx<0 then dx=0 end
            if c.sy*dy<0 then dy=0 end
            tears[#tears+1]={x=x,y=y,vx=c.sx*10+dx,vy=c.sy*10+dy}
        end
        p.FireDelay=max(0,p.FireDelay-1)
        for i=#tears,1,-1 do
            local q=tears[i]
            local dx,dy=q.x-e.Position.X,q.y-e.Position.Y
            local vx,vy=q.vx-e.Velocity.X,q.vy-e.Velocity.Y
            local f=min(1,max(0,-(dx*vx+dy*vy)/max(1e-9,vx*vx+vy*vy)))
            q.x,q.y=q.x+q.vx,q.y+q.vy
            if (dx+f*vx)^2+(dy+f*vy)^2<(e.Size+5)^2 then
                hits=hits+1
                table.remove(tears,i)
            elseif not move.free(r,q.x,q.y,2) then table.remove(tears,i) end
        end
        for _,h in ipairs(entities) do
            local dx,dy=x-h.Position.X,y-h.Position.Y
            local vx,vy=p.Position.X-x-h.Velocity.X,p.Position.Y-y-h.Velocity.Y
            local f=min(1,max(0,-(dx*vx+dy*vy)/max(1e-9,vx*vx+vy*vy)))
            gap=min(gap,sqrt((dx+f*vx)^2+(dy+f*vy)^2)-p.Size-h.Size)
            if gap<0 and not contact then contact=t end
        end
        u=u+speed
        e.Position=at(u,0)
        speed=min(14,speed+accel)
        if trace then print(t,x,y,c.mx,c.my,gap) end
    end
    local dist=sqrt((p.Position.X-e.Position.X)^2+(p.Position.Y-e.Position.Y)^2)
    return {seed=seed,ticks=t,speed=p.MoveSpeed,room=vertical and "vertical" or "horizontal",
        variant=mode,clear=true,shots=shots,hits=hits,gap=gap,contact=contact,
        damage=contact and 1 or 0,finish=dist}
end
