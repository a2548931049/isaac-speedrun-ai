-- Fixed synthetic inputs for comparing controllers. Physics and collision
-- checks here are independent of the release's arena and scoring functions.
local Pilot=include("speedrun_ai.pilot")
local crossing=dofile(TEST_ROOT.."/bench/patrol.lua")
local entrance=dofile(TEST_ROOT.."/bench/entrance.lua")
local spikes=dofile(TEST_ROOT.."/bench/spikes.lua")
local hunter=dofile(TEST_ROOT.."/bench/hunter.lua")
local cfg=include("speedrun_ai.config")
local E,G=EntityType,GridEntityType
local sin,cos,pi,sqrt,abs,min,max=math.sin,math.cos,math.pi,math.sqrt,math.abs,math.min,math.max

local function hit(x,y,dx,dy,r)
    local t=max(0,min(1,-(x*dx+y*dy)/max(0.00001,dx*dx+dy*dy)))
    return (x+t*dx)^2+(y+t*dy)^2 < r*r
end

local function free(room,x,y,r)
    if x<60+r or y<140+r or x>580-r or y>420-r then return false end
    for _,wall in ipairs(room.blocks) do
        if max(0,abs(x-wall.X)-20)^2+max(0,abs(y-wall.Y)-20)^2 < r*r then return false end
    end
    return true
end

local function step(p,c,room,legacy)
    local mx,my=c.mx or 0,c.my or 0
    assert(mx*mx+my*my<=1.0001,"Invalid stick length")
    local v=p.Velocity
    local drag,drive,blend=0.78,0.96*p.MoveSpeed,0.5
    if not legacy then
        if abs(mx)<0.025 then mx=0 end
        if abs(my)<0.025 then my=0 end
        drag=(mx==0 and my==0) and 0.775 or 0.62
        drive=0.98*p.MoveSpeed+0.155*(mx*v.X+my*v.Y)
        blend=0.544
    end
    local vx,vy=drag*v.X+drive*mx,drag*v.Y+drive*my
    local x,y=p.Position.X,p.Position.Y
    local u,w=x+(2-blend)*v.X+blend*vx,y+(2-blend)*v.Y+blend*vy
    if free(room,u,y,p.Size) then x=u else vx=0 end
    if free(room,x,w,p.Size) then y=w else vy=0 end
    p.Position,p.Velocity=Vector(x,y),Vector(vx,vy)
end

return function(scene,seed,trace,legacy)
    if scene=="entrance" then
        local speed=({0.65,1,1.3,2})[1+(seed-1)//4%4]
        local mode=(seed-1)%4
        local previous=mode==1 and RoomType.ROOM_ANGEL or RoomType.ROOM_DEVIL
        if mode==2 then previous=nil end
        local t,stepped,closest=entrance(speed,previous,({160,160,200,400})[mode+1],trace)
        local good=t>0 and (mode==3 and not stepped or mode<3 and stepped and closest>25^2)
        return {ticks=t>0 and t or 190,clear=good,damage=0,shots=0,hits=0,seed=seed}
    end
    if scene=="spikes" then
        local speed=({0.65,1,1.3,2})[1+(seed-1)//12%4]
        local t,damage,turns=spikes(speed,(seed-1)%12*10,trace)
        return {ticks=t>0 and t or 600,clear=t>0 and turns==0,damage=damage and 1 or 0,shots=0,hits=0,seed=seed}
    end
    if scene=="hunter" then
        local t,gap=hunter(seed,trace)
        return {ticks=t>0 and t or 200,clear=t>0,damage=gap<90 and 1 or 0,shots=0,hits=0,seed=seed}
    end
    if scene=="patrol" then
        local speed=({0.65,1,1.3,2})[1+(seed-1)//16%4]
        local phase=(seed-1)//2%8*5
        local ticks,distance=crossing(speed,phase,seed%2==0,trace)
        return {ticks=ticks==0 and 320 or ticks,clear=ticks>0,damage=distance<26 and 1 or 0,
            shots=0,hits=0,seed=seed}
    end
    local rng=seed*7919+137
    local function rand()
        rng=(rng*48271)%2147483647
        return rng/2147483647
    end
    local ai,p,r,l=Pilot.new(cfg),fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.paused,world.time=p,r,l,false,0
    local foes,bullets,tears,nextId={},{},{},100
    local inv,damage,shots,hits=0,0,0,0
    p.GetDamageCooldown=function() return inv end
    local function entity(t,x,y,size)
        local e=fakeEntity(t,x,y)
        nextId=nextId+1
        e.InitSeed,e.Size,e.FrameCount=nextId,size,0
        return e
    end
    local function shot(x,y,speed,a,turn)
        local b=entity(E.ENTITY_PROJECTILE,x,y,5)
        b.Velocity,b.turn=Vector(speed*cos(a),speed*sin(a)),turn or 0
        b.ProjectileFlags=0
        if b.turn~=0 then
            b.ProjectileFlags=b.turn<0 and ProjectileFlags.CURVE_LEFT or ProjectileFlags.CURVE_RIGHT
            b.HasProjectileFlags=function(self,f) return (self.ProjectileFlags & f)~=0 end
        end
        bullets[#bullets+1]=b
    end
    local function foe(t,x,y,hp,size)
        local e=entity(t,x,y,size or 13)
        e.HitPoints=hp
        foes[#foes+1]=e
        return e
    end
    local function rock(i,j)
        r:put(i,j,G.GRID_ROCK,GridCollisionClass.COLLISION_SOLID)
        r.blocks[#r.blocks+1]=r:GetGridPosition(i+j*r.w)
    end
    local function hurt()
        if inv==0 then damage,inv=damage+1,30 end
    end
    local function result(t,clear)
        return {ticks=t,clear=clear,damage=damage,shots=shots,hits=hits,seed=seed}
    end
    local speed=({0.75,1,1.25,1.55})[1+seed%4]
    local side=seed%2==0 and 1 or -1
    p.MoveSpeed=speed
    p.FireDelay=seed%10
    r.clear,r.blocks=false,{}
    local limit,defend=400,false
    local phase=rand()*2*pi
    if scene=="cross" or scene=="curve" or scene=="waves" then
        defend=true
        limit=scene=="waves" and 74 or 32
        p.Velocity=Vector(3.5*speed*cos(phase),3.5*speed*sin(phase))
        foe(E.ENTITY_HORF,525,280+side*64,99)
        if scene~="waves" then
            local count=scene=="curve" and 9 or 13
            for i=1,count do
                local a=phase+2*pi*(i+rand()*0.32)/count
                local d=95+rand()*40
                local turn=scene=="curve" and (i%2==0 and 1 or -1)*(0.045+rand()*0.038) or 0
                local v=7+rand()*6
                shot(320+d*cos(a),280+d*sin(a),v,a+pi-(turn*d/v)*0.5+(rand()-0.5)*0.58,turn)
            end
        end
    elseif scene=="after" then
        -- No live targets, and sometimes the engine has not yet set IsClear.
        r.clear=seed%2==0
        limit=125
        p.Position,p.Velocity=Vector(133,280+side*40),Vector(3.7*speed,0)
        l:add(85,1,RoomType.ROOM_BOSS)
        r:door(2,85,RoomType.ROOM_BOSS,false)
        for i=1,5 do
            local angle=pi+(rand()-0.5)*0.22
            shot(290+i*45,280+side*40+(rand()-0.5)*92,8+rand()*6,angle)
        end
    elseif scene=="sidestep" then
        p.Position=Vector(185,280)
        local e=foe(E.ENTITY_GAPER,405,185+rand()*185,17.5)
        e.Velocity=Vector(0,side*(1.8+rand()*3.2))
    elseif scene=="pursuit" then
        p.Position=Vector(170,280)
        for i=1,3 do
            local e=foe(E.ENTITY_GAPER,350+rand()*160,182+(i-1)*91+rand()*16,10.5)
            e.speed=2.5+rand()*1.8
        end
    elseif scene=="cover" then
        p.Position=Vector(123,190+rand()*180)
        local gap=1+(seed%7)
        for j=1,7 do if j~=gap then rock(7,j) end end
        if gap>4 then rock(5,2) else rock(5,6) end
        foe(E.ENTITY_HORF,480,165+rand()*230,14)
    elseif scene=="shell" then
        -- A single covered enemy, observed on floor 3 of 9MG0 STXY.
        -- It waits for a clear lane and closes again after a short window.
        limit=240
        p.Position=Vector(394+rand()*12,287)
        for i=6,10,2 do rock(i,4) end
        local e=foe(E.ENTITY_HOST,195,287,3.5)
        e.CollisionDamage,e.open=0,0
        e.IsVulnerableEnemy=function(self) return self.open>0 end
    elseif scene=="swarm" then
        limit=540
        p.Position=Vector(250,280)
        for i=1,3 do
            local e=foe(E.ENTITY_HORF,475+rand()*50,175+(i-1)*91+rand()*26,10.5)
            e.rate,e.offset=35+math.floor(rand()*10),math.floor(rand()*26)
        end
        local e=foe(E.ENTITY_GAPER,100,280+side*49,14)
        e.speed=2.8+rand()
    else error("Unknown benchmark "..scene) end
    for t=1,limit do
        world.time,r.frame=t,t+30
        local x,y=p.Position.X,p.Position.Y
        world.entities={}
        if scene=="waves" and t%14==1 then
            for i=1,3 do
                local a=phase+i*2*pi/3+t*0.05
                local u,v=320+238*cos(a),280+127*sin(a)
                local angle=math.atan(y-v,x-u)
                for k=-1,1 do shot(u,v,8.8,angle+0.235*k) end
            end
        end
        for _,e in ipairs(foes) do
            local u,v=e.Position.X,e.Position.Y
            local dx,dy=x-u,y-v
            if e.Type==E.ENTITY_HOST then
                local visible=dx*dx+dy*dy<170^2
                for k=1,15 do
                    if not free(r,u+dx*k/16,v+dy*k/16,2) then visible=false break end
                end
                if e.open>0 then e.open=e.open-1
                elseif visible then e.open=26 end
            end
            if e.speed then
                local d=max(1,sqrt(dx*dx+dy*dy))
                e.Velocity=Vector(dx/d*e.speed,dy/d*e.speed)
            elseif e.rate and (t+e.offset)%e.rate==0 then
                local a=math.atan(dy,dx)
                for k=-1,1 do shot(u,v,9,a+k*0.22) end
            end
            world.entities[#world.entities+1]=e
        end
        for _,e in ipairs(bullets) do world.entities[#world.entities+1]=e end
        if scene=="after" and t>=11 then r.clear=true end
        local c=ai:tick(Game(),p)
        if trace then
            print(("%s #%d t%d pos=%.1f,%.1f %s move=%.2f,%.2f fire=%.2f,%.2f hp=%.1f dmg=%d"):format(
              scene,seed,t,x,y,c.action,c.mx or 0,c.my or 0,c.sx or 0,c.sy or 0,
              c.target and c.target.hp or 0,damage))
        end
        local sx,sy=c.sx or 0,c.sy or 0
        local v=p.Velocity
        step(p,c,r,legacy)
        if not defend and (sx~=0 or sy~=0) and p.FireDelay<=0 then
            p.FireDelay=p.MaxFireDelay+1
            shots=shots+1
            local driftX,driftY=0.42*v.X,0.42*v.Y
            if not legacy then
                -- Fit to velocity samples at cooldown reset and the preceding tick.
                driftX,driftY=0.54*v.X+0.66*p.Velocity.X,0.54*v.Y+0.66*p.Velocity.Y
                if sx*driftX<0 then driftX=0 end
                if sy*driftY<0 then driftY=0 end
            end
            tears[#tears+1]={x=x,y=y,dx=10*sx+driftX,dy=10*sy+driftY,life=25}
        end
        p.FireDelay=max(0,p.FireDelay-1)
        local dx,dy=p.Position.X-x,p.Position.Y-y
        inv=max(0,inv-1)
        for i=#bullets,1,-1 do
            local b=bullets[i]
            local u,v=b.Position.X,b.Position.Y
            local a=b.turn
            local bx=b.Velocity.X*cos(a)-b.Velocity.Y*sin(a)
            local by=b.Velocity.X*sin(a)+b.Velocity.Y*cos(a)
            if hit(x-u,y-v,dx-bx,dy-by,p.Size+b.Size) then
                hurt()
                table.remove(bullets,i)
            elseif not free(r,u+bx,v+by,0.1) then table.remove(bullets,i)
            else b.Position,b.Velocity,b.FrameCount=Vector(u+bx,v+by),Vector(bx,by),b.FrameCount+1 end
        end
        for i=#tears,1,-1 do
            local b=tears[i]
            b.life=b.life-1
            local remove=not free(r,b.x+b.dx,b.y+b.dy,2)
            if not remove then
                for j=#foes,1,-1 do
                    local e=foes[j]
                    if e:IsVulnerableEnemy() and hit(b.x-e.Position.X,b.y-e.Position.Y,b.dx-e.Velocity.X,b.dy-e.Velocity.Y,e.Size+5) then
                        remove,hits,e.HitPoints=true,hits+1,e.HitPoints-p.Damage
                        if e.HitPoints<=0 then table.remove(foes,j) end
                        break
                    end
                end
            end
            if remove or b.life<=0 then table.remove(tears,i)
            else b.x,b.y=b.x+b.dx,b.y+b.dy end
        end
        for _,e in ipairs(foes) do
            local u,v=e.Position.X,e.Position.Y
            local ex,ey=e.Velocity.X,e.Velocity.Y
            if hit(x-u,y-v,dx-ex,dy-ey,p.Size+e.Size) then hurt() end
            if not free(r,u+ex,v+ey,e.Size) then ey=-ey end
            e.Position,e.Velocity=Vector(u+ex,v+ey),Vector(ex,ey)
        end
        if scene=="after" then
            if p.Position.X>562 and abs(p.Position.Y-280)<18 and (c.mx or 0)>0 then return result(t,true) end
        elseif not defend and #foes==0 then return result(t,true) end
    end
    return result(limit,defend)
end
