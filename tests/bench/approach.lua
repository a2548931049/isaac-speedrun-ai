-- Local pressure near the edge of a room. All launches use the
-- simulated player or a visible mark. Only current actors reach Pilot.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local E=EntityType
local min,max,sqrt,abs=math.min,math.max,math.sqrt,math.abs
local rooms={dirt="5.3706",hoppers="1.367",gurgling="5.5140",whistle="5.1121",
    pooter="1.22",["little-haunt"]="5.5013",["dead-end"]="1.1188"}
local function yes() return true end
local function self(e) return e end
local function sprite(e) return e.anim end
local function frame(e) return e.frame end

return function(scene,seed,trace)
    local mix=scene=="hop-mix"
    if mix then scene="hoppers" end
    local walled=scene:sub(-5)=="-wall"
    if walled then scene=scene:sub(1,-6) end
    if not rooms[scene] then return end
    local n=seed-1
    local state=seed*7019+83
    local function rand()
        state=state*48271%2147483647
        return state/2147483647
    end
    local sx,sy=n%2==0 and 1 or -1,n//2%2==0 and 1 or -1
    local function pos(x,y) return Vector(320+sx*x,280+sy*y) end
    local function vec(x,y) return Vector(sx*x,sy*y) end
    local p,r,l,ai=fakePlayer(),fakeRoom(),fakeLevel(),Pilot.new(cfg)
    local actors={}
    world.p,world.room,world.level,world.paused,world.entities=p,r,l,false,actors
    r.kind,r.clear,r.blocks=rooms[scene]:sub(1,1)=="5" and RoomType.ROOM_BOSS or RoomType.ROOM_DEFAULT,false,{}
    local function spawn(kind,variant,x,y,radius,anim)
        local e=fakeEntity(kind,0,0)
        e.InitSeed,e.Size,e.Variant,e.Position=100+#actors,radius,variant,pos(x,y)
        e.GetSprite,e.GetAnimation,e.GetFrame,e.ToNPC=self,sprite,frame,self
        e.TargetPosition,e.V1=Vector(0,0),Vector(0,0)
        e.HitPoints,e.anim,e.frame=35,anim or "Idle",0
        actors[#actors+1]=e
        return e
    end
    local function pit(x,y)
        r:put(7+sx*x,4+sy*y,GridEntityType.GRID_PIT,GridCollisionClass.COLLISION_PIT)
    end
    local speed=({0.8,1,1.2})[1+n//4%3]
    local drift=rand()*5-2.5
    local px,py=80*rand()-40,65+rand()*52
    p.Velocity,p.MoveSpeed,p.FireDelay=vec(rand()*5-2.5,drift),speed,n%11
    local launch,limit=2+n//12%7,28
    local main
    if scene=="dirt" then
        main=spawn(E.ENTITY_POLYCEPHALUS,0,px+rand()*50-25,py-62-rand()*65,20,"Dirt")
        main.IsBoss,main.EntityCollisionClass=yes,0
        main.Velocity=vec(rand()-0.5,3.2+0.5*rand())
        spawn(E.ENTITY_POLYCEPHALUS,0,px,-74,20).IsBoss=yes
        launch=11+n//4%11
        limit=36
    elseif scene=="hoppers" then
        py=98+rand()*31
        -- The mixed group crosses all three speeds with all group sizes.
        -- Keep the original hoppers IDs fixed for reproducing #42.
        local count=mix and 1+n//12%3 or 1+n//4%3
        for i=1,count do
            local x=({160,0,-120})[i]+rand()*22-11
            local y=({120,-40,-40})[i]+rand()*20-10
            local e=spawn(E.ENTITY_HOPPER,mix and (n//36+i)%2 or n%2,x,y,13)
            e.mark=pos(40*math.floor(px/40+rand()),120)
            e.start=launch+math.floor(4*rand())
            main=main or e
        end
        limit=34
    elseif scene=="gurgling" then
        py=56+rand()*56
        for i=1,2 do
            local side=i==1 and 1 or -1
            local e=spawn(E.ENTITY_GURGLING,1,px-side*(86+rand()*86),py+rand()*36-18,13,"WalkVert")
            e.start,e.IsBoss=launch+i-1,yes
            e.Velocity,e.accel=vec(0,rand()*3-1.5),vec(side*1.95,0)
            main=main or e
        end
    elseif scene=="dead-end" then
        -- Three cells terminate in a pit. The horizontal lane at the
        -- mouth is wide enough to pass one pursuer before it closes in.
        for y=-1,1 do pit(-5,y) pit(-3,y) end
        pit(-4,2)
        move.refresh(r)
        px,py=-123-rand()*43,-86-rand()*33
        p.Velocity=vec(-1.7-rand()*2,0.2+rand()*1.5)
        main=spawn(E.ENTITY_GLOBIN,0,px+60+rand()*84,-91-rand()*24,13,"WalkHori")
        main.Velocity=vec(-3.6,rand()-0.5)
        limit=52
    else
        local whistle,fly=scene=="whistle",scene=="pooter"
        local dx=38+rand()*(whistle and 100 or 65)
        if walled then
            if whistle then
                px,py,dx=164+rand()*5,78+rand()*15,41+rand()*22
                pit(5,2)
                pit(6,3)
            else
                px,py,dx=212+rand()*30,rand()*46-23,32+rand()*35
                pit(5,2)
                pit(5,-2)
            end
            move.refresh(r)
        end
        main=spawn(whistle and E.ENTITY_DINGLE or fly and E.ENTITY_POOTER or E.ENTITY_THE_HAUNT,
            whistle and 1 or fly and 0 or 10,px-dx,py+rand()*32-16,whistle and 20 or fly and 17 or 13)
        if whistle then
            main.IsBoss=yes
            if n//3%2==0 then
                for i=-3,3 do
                    local e=spawn(E.ENTITY_EFFECT,EffectVariant.CREEP_SLIPPERY_BROWN,
                        px-34,py+16*i,17)
                    e.Scale,e.ToEffect,e.SpawnerType=1,self,E.ENTITY_DINGLE
                end
            end
        elseif fly then main.CollisionDamage=0 end
        main.cue=whistle and "Whistle" or fly and "Attack" or "Shoot"
        main.delay=whistle and 18 or fly and 7 or 6
        p.Velocity=vec(-rand()*4,drift)
        if walled then
            launch=1+n//12%4
            if whistle then
                p.Velocity=vec(0,drift*0.2)
                for i=-3,3 do
                    local e=spawn(E.ENTITY_EFFECT,EffectVariant.CREEP_SLIPPERY_BROWN,px+i*16,py-74,18)
                    e.Scale,e.ToEffect,e.SpawnerType=1,self,E.ENTITY_DINGLE
                end
            else
                p.Velocity=vec(-rand()*2-1,drift)
                local e=spawn(E.ENTITY_PROJECTILE,0,px-15+rand()*24,py-78,5)
                e.Velocity,e.SpawnerType=vec(0,7),E.ENTITY_POOTER
            end
        end
        limit=launch+main.delay+15
    end
    p.Position=pos(px,py)
    assert(move.free(r,p.Position.X,p.Position.Y,p.Size))
    local gap,contact,shots,inside=math.huge,nil,0,0
    local function test(x,y,u,v,dx,dy,size,t)
        local rx,ry=x-u,y-v
        local vx,vy=p.Position.X-x-dx,p.Position.Y-y-dy
        local k=min(1,max(0,-(rx*vx+ry*vy)/max(1e-8,vx^2+vy^2)))
        gap=min(gap,sqrt((rx+k*vx)^2+(ry+k*vy)^2)-p.Size-size)
        if gap<0 then contact=contact or t end
    end
    for t=1,limit do
        local x,y=p.Position.X,p.Position.Y
        world.time,r.frame=t,t+45
        for _,e in ipairs(actors) do
            e.FrameCount=(e.FrameCount or 0)+1
            if e.cue and t>=launch then e.anim,e.frame=e.cue,t-launch+1 end
            if e.start and t>=e.start then
                local age=t-e.start+1
                if e.mark then
                    e.anim,e.frame,e.TargetPosition="Hop",age,e.mark
                elseif e.accel then
                    e.anim,e.frame,e.V1=age==1 and "ChargeUp" or "ChargeRight",age%4,e.accel
                end
            end
        end
        local c=ai:tick(Game(),p)
        if p.FireDelay<=0 and ((c.sx or 0)~=0 or (c.sy or 0)~=0) then
            p.FireDelay,shots=p.MaxFireDelay+1,shots+1
        end
        p.FireDelay=max(0,p.FireDelay-1)
        move.step(p,c,r)
        if scene=="dead-end" and sy*(p.Position.Y-280)>-60 and abs(sx*(p.Position.X-320)+160)<20 then
            inside=inside+1
        end
        for _,e in ipairs(actors) do
            local u,v=e.Position.X,e.Position.Y
            local dx,dy=e.Velocity.X,e.Velocity.Y
            if scene=="dirt" and e==main and t<=launch then
                local k=3.5/max(1,sqrt((x-u)^2+(y-v)^2))
                dx,dy=0.48*dx+0.52*k*(x-u),0.48*dy+0.52*k*(y-v)
                if t==launch then e.anim,e.EntityCollisionClass="Emerge",4 end
            elseif e.mark and t>=e.start then
                local age=e.frame+1
                local k=age<=4 and 0.0035 or 0.035
                dx,dy=0.7*dx+k*(e.mark.X-u),0.7*dy+k*(e.mark.Y-v)
                if age==8 and n//6%2==0 then dy=dy-sy*6 end
            elseif e.accel and t>=e.start then
                dx,dy=0.9*dx+e.accel.X,0.9*dy+e.accel.Y
            elseif e.Type==E.ENTITY_GLOBIN then
                local k=4.3/max(1,sqrt((x-u)^2+(y-v)^2))
                dx,dy=0.45*dx+0.55*k*(x-u),0.45*dy+0.55*k*(y-v)
            elseif e.Type==E.ENTITY_DIP then
                dx,dy=0.84*dx,0.84*dy
            end
            if e.Type~=E.ENTITY_PROJECTILE then
                if not move.free(r,u+dx,v,e.Size) then dx=0 end
                if not move.free(r,u+dx,v+dy,e.Size) then dy=0 end
            end
            if e.Type~=E.ENTITY_EFFECT and e.EntityCollisionClass~=0 and e.CollisionDamage>0 then
                test(x,y,u,v,dx,dy,e.Size,t)
            end
            e.Position,e.Velocity=Vector(u+dx,v+dy),Vector(dx,dy)
        end
        if main.delay and main.frame==main.delay-1 then
            local u,v=main.Position.X,main.Position.Y
            local d=max(1,sqrt((x-u)^2+(y-v)^2))
            local nx,ny=(x-u)/d,(y-v)/d
            local dip=scene=="whistle"
            local e=spawn(dip and E.ENTITY_DIP or E.ENTITY_PROJECTILE,dip and 2 or 0,0,0,dip and 9 or 5)
            local offset=dip and 34+rand()*24 or 0
            local side=dip and rand()*22-11 or 0
            local pace=dip and 15 or scene=="pooter" and 7 or 10
            e.Position=Vector(u+nx*offset+ny*side,v+ny*offset-nx*side)
            e.Velocity,e.SpawnerType,e.FrameCount=Vector(pace*nx,pace*ny),main.Type,0
            -- No fictitious segment between the spawner and a new Dip.
            local px,py=p.Position.X,p.Position.Y
            test(px,py,e.Position.X,e.Position.Y,0,0,e.Size,t)
        end
        if trace then print(t,p.Position.X,p.Position.Y,c.action,main.Position.X,main.Position.Y,gap) end
    end
    return {seed=seed,room=rooms[scene],speed=speed,phase=launch,drift=drift,ticks=limit,clear=true,
        damage=contact and 1 or 0,contact=contact,gap=gap,shots=shots,hits=0,inside=inside}
end
