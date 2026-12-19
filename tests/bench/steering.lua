-- Closed-loop dodge check. The pursuers steer toward the current player
-- before each decision. No future turns, paths or scoring data reach Pilot.
-- The first 576 cases cover the full grid. This is a 36-tick exposure,
-- without kills or knockback, not a clear-time test or an engine replica.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local min,max,sin,cos=math.min,math.max,math.sin,math.cos

-- Three observed approaches to the corner. Subsequent trajectories are
-- generated from the simulated player, not read from the recording.
local starts={
    {{543.3,383.4,-0.8,1.3},{425,276,3.5,1},{512,291,3.4,2.7},{459,285,3.7,1.3},{427,310,4.2,1.1}},
    {{520.5,406.7,1.1,1},{464,307,-0.4,2.6},{520,276,1.6,0.3},{502,305,1.7,0.4},{475,348,0.7,3.7}},
    {{550.6,409.3,1.4,-0.2},{469,323,1,1.5},{525,288,0.6,2},{489,362,2,1.4}},
}

return function(seed,trace,crowd)
    local n=seed-1
    local speed=({0.8,1,1.25})[1+n%3]
    local pace=({4,6,8})[1+n//3%3]
    local rate=n//9%2==0 and 0.08 or 0.20
    local count=1+n//18%2
    local wall=n//36%2==1
    local drift=n//72%2==0 and -2.5 or 2.5
    local angle=({-0.72,-0.24,0.24,0.72})[1+n//144%4]
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    local x0=wall and 105 or 320
    p.Position,p.Velocity,p.MoveSpeed,p.FireDelay=Vector(x0,280),Vector(0,drift),speed,0
    r.clear,r.blocks=false,{}
    world.p,world.room,world.level,world.paused,world.entities=p,r,l,false,{}
    local headings={}
    if crowd and n>=216 then
        -- Fresh geometries unrelated to a saved pose. Three to five enemies
        -- converge from the open side of a room, with independent headings.
        local state=seed*7919+137
        local function rand()
            state=state*48271%2147483647
            return state/2147483647
        end
        local sx,sy=n%2==0 and 1 or -1,n//2%2==0 and 1 or -1
        local x,y=485+rand()*77,347+rand()*60
        count=3+math.floor(rand()*3)
        pace,rate=2.5+2*rand(),0.10+0.26*rand()
        speed,drift,angle=0.8+0.5*rand(),rand()*4-2,rand()*0.35
        p.Position=Vector(320+sx*(x-320),280+sy*(y-280))
        p.MoveSpeed,p.Velocity=speed,Vector(sx*drift,sy*(rand()*4-2))
        for i=1,count do
            local a=angle+1.14*(i-1)/(count-1)
            local d=67+rand()*74
            local u,v=x-d*cos(a),y-d*sin(a)
            local e=fakeEntity(EntityType.ENTITY_ATTACKFLY,320+sx*(u-320),280+sy*(v-280))
            e.InitSeed,e.Size,e.HitPoints=100+i,17,5
            headings[i]=math.atan(sy*sin(a),sx*cos(a))+rand()-0.5
            world.entities[i]=e
        end
        wall=true
    elseif crowd then
        -- 3 speeds x 4 reflections x 2 turn limits x 3 starts x 3 paces.
        local sx,sy=n//3%2==0 and 1 or -1,n//6%2==0 and 1 or -1
        angle=1+n//24%3
        rate=n//12%2==0 and 0.14 or 0.32
        pace=({2.8,3.5,4.2})[1+n//72%3]
        local setup=starts[angle]
        count,wall,drift=#setup-1,true,sy*setup[1][4]
        for i,z in ipairs(setup) do
            local x,y=320+sx*(z[1]-320),280+sy*(z[2]-280)
            if i==1 then
                p.Position,p.Velocity=Vector(x,y),Vector(sx*z[3],sy*z[4])
            else
                local e=fakeEntity(EntityType.ENTITY_ATTACKFLY,x,y)
                e.InitSeed,e.Size,e.HitPoints=100+i,17,5
                world.entities[i-1],headings[i-1]=e,math.atan(sy*z[4],sx*z[3])
            end
        end
    end
    for i=1,crowd and 0 or count do
        local offset=i==1 and angle or (angle>0 and -0.92 or 0.92)
        local e=fakeEntity(EntityType.ENTITY_GAPER,x0+100*cos(offset),280+100*sin(offset))
        e.InitSeed,e.Size,e.HitPoints=100+i,13,50
        headings[i]=offset+math.pi+(offset>0 and 0.5 or -0.5)
        world.entities[i]=e
    end
    local pilot,contact,shots,gap=Pilot.new(cfg),nil,0,math.huge
    for t=1,36 do
        world.time,r.frame=t,t+30
        local x,y=p.Position.X,p.Position.Y
        for i,e in ipairs(world.entities) do
            local u,v,a=e.Position.X,e.Position.Y,headings[i]
            local delta=math.atan(y-v,x-u)-a
            a=a+min(rate,max(-rate,math.atan(sin(delta),cos(delta))))
            headings[i]=a
            local dx,dy=pace*cos(a),pace*sin(a)
            if not move.free(r,u+dx,v,e.Size) then dx=0 end
            if not move.free(r,u+dx,v+dy,e.Size) then dy=0 end
            e.FrameCount,e.Velocity=t,Vector(dx,dy)
        end
        local c=pilot:tick(Game(),p)
        if p.FireDelay<=0 and ((c.sx or 0)~=0 or (c.sy or 0)~=0) then
            shots,p.FireDelay=shots+1,p.MaxFireDelay+1
        end
        p.FireDelay=max(0,p.FireDelay-1)
        move.step(p,c,r)
        for _,e in ipairs(world.entities) do
            local u,v,dx,dy=e.Position.X,e.Position.Y,e.Velocity.X,e.Velocity.Y
            local rx,ry=x-u,y-v
            local vx,vy=p.Position.X-x-dx,p.Position.Y-y-dy
            local f=min(1,max(0,-(rx*vx+ry*vy)/max(1e-9,vx*vx+vy*vy)))
            gap=min(gap,math.sqrt((rx+f*vx)^2+(ry+f*vy)^2)-p.Size-e.Size)
            if gap<0 and not contact then contact=t end
            e.Position=Vector(u+dx,v+dy)
        end
        if trace then print(t,x,y,c.action,gap,contact) end
    end
    return {seed=seed,ticks=36,speed=speed,drift=drift,room=wall and "wall" or "open",
        variant=count,pace=pace,rate=rate,phase=angle,clear=true,shots=shots,hits=0,
        gap=gap,contact=contact,damage=contact and 1 or 0}
end
