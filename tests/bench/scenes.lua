-- Fixed synthetic inputs for comparing controllers. Physics and collision
-- checks here are independent of the release's arena and scoring functions.
local Pilot=include("speedrun_ai.pilot")
local crossing=dofile(TEST_ROOT.."/bench/patrol.lua")
local spikeLoop=dofile(TEST_ROOT.."/bench/spike_loop.lua")
local entrance=dofile(TEST_ROOT.."/bench/entrance.lua")
local spikes=dofile(TEST_ROOT.."/bench/spikes.lua")
local hunter=dofile(TEST_ROOT.."/bench/hunter.lua")
local budget=dofile(TEST_ROOT.."/bench/budget.lua")
local movement=dofile(TEST_ROOT.."/bench/movement.lua")
local cfg=include("speedrun_ai.config")
local E,G=EntityType,GridEntityType
local sin,cos,pi,sqrt,abs,min,max=math.sin,math.cos,math.pi,math.sqrt,math.abs,math.min,math.max

local function hit(x,y,dx,dy,r)
    local t=max(0,min(1,-(x*dx+y*dy)/max(0.00001,dx*dx+dy*dy)))
    return (x+t*dx)^2+(y+t*dy)^2 < r*r
end

local free,step=movement.free,movement.step

local function simulate(scene,seed,trace,legacy,gear,volley,shopper)
    if scene=="entrance" then
        local speed=({0.65,1,1.3,2})[1+(seed-1)//4%4]
        local mode=(seed-1)%4
        local previous=mode==1 and RoomType.ROOM_ANGEL or RoomType.ROOM_DEVIL
        if mode==2 then previous=nil end
        local t,stepped,closest,reason=entrance(speed,previous,({160,160,200,400})[mode+1],trace)
        local good=t>0 and (mode==3 and not stepped or mode<3 and stepped and closest>25^2)
        return {ticks=t>0 and t or 190,clear=good,damage=0,shots=0,hits=0,seed=seed,speed=speed,
            variant=({"devil","angel","takeover","far"})[mode+1],timeout=reason=="timeout",
            reason=reason or (not good and "entry_guard" or nil)}
    end
    if scene=="spikes" or scene=="spikes-back" then
        -- Preserve the original first 48 IDs, then fill in the other nine offsets.
        local speed=({0.65,1,1.3,2})[1+(seed-1)//12%4]
        local offset=(seed-1)%12*10+(seed-1)//48%10
        local t,damage,turns,first,wait=spikes(speed,offset,trace,scene=="spikes-back")
        return {ticks=t>0 and t or 600,clear=t>0 and turns==0,damage=damage and 1 or 0,shots=0,hits=0,
            seed=seed,speed=speed,phase=offset,returns=turns,timeout=t==0,contact=first,wait=wait}
    end
    if scene=="budget" then
        return budget(seed,trace)
    end
    if scene=="hunter" then
        local t,gap,speed,n,duration,drift=hunter(seed,trace)
        return {ticks=t>0 and t or 200,clear=t>0,damage=gap<90 and 1 or 0,shots=0,hits=0,
            seed=seed,speed=speed,variant=n,phase=duration,drift=drift,timeout=t==0}
    end
    if scene=="patrol" then
        local speed=({0.65,1,1.3,2})[1+(seed-1)//16%4]
        local phase=(seed-1)//2%8*5
        local ticks,distance=crossing(speed,phase,seed%2==0,trace)
        return {ticks=ticks==0 and 320 or ticks,clear=ticks>0,damage=distance<26 and 1 or 0,
            shots=0,hits=0,seed=seed,speed=speed,phase=phase,variant=seed%2==0 and "back" or "out",timeout=ticks==0}
    end
    local rng=seed*7919+137
    local function rand()
        rng=(rng*48271)%2147483647
        return rng/2147483647
    end
    local ai,p,r,l=Pilot.new(cfg),shopper or fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.paused,world.time=p,r,l,false,0
    local foes,bullets,tears,nextId={},{},{},100
    if gear==1 then p.MaxFireDelay=6 end
    if gear==2 then p.Damage=7 end
    -- Factorial comparison. Keep the opponent, phase and geometry fixed.
    -- Approximate eye spacing and beam tracking independently of Build.read.
    local two,focus=volley and volley%2==1,volley and volley>=2
    if two then p.items[CollectibleType.COLLECTIBLE_20_20],p.Damage=true,2.8 end
    if focus then
        p.items[CollectibleType.COLLECTIBLE_TRACTOR_BEAM]=true
        p.MaxFireDelay,p.ShotSpeed=30/(30/11+1)-1,1.16
    end
    if shopper then
        two,focus=p.items[CollectibleType.COLLECTIBLE_20_20],p.items[CollectibleType.COLLECTIBLE_TRACTOR_BEAM]
    end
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
        return {ticks=t,clear=clear,damage=damage,shots=shots,hits=hits,seed=seed,speed=p.MoveSpeed,timeout=not clear}
    end
    local speed=({0.75,1,1.25,1.55})[1+seed%4]
    local side=seed%2==0 and 1 or -1
    p.MoveSpeed=speed
    p.FireDelay=seed%p.MaxFireDelay
    r.clear,r.blocks=false,{}
    local limit,defend=400,false
    local phase=rand()*2*pi
    local dirX,dirY=0,0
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
    elseif scene=="alcove" then
        -- 2SHV F7JA, 1.347 after the outer pair dies. There is a short
        -- path through the shooters and a safe one around the rocks.
        r.h,limit=16,570
        function r:IsPositionInRoom(v) return v.X>40 and v.X<600 and v.Y>120 and v.Y<720 end
        p.Position=Vector(320+side*62,(seed-1)//2%2==0 and 403 or 397)
        for _,row in ipairs({5,6,8,9}) do
            rock(6,row)
            rock(8,row)
            if row==6 or row==8 then rock(5,row) rock(9,row) end
        end
        for _,row in ipairs({1,2,3,12,13,14}) do
            local x=row<=3 and 4-row or row-11
            rock(x,row)
            rock(14-x,row)
        end
        for _,y in ipairs({360,440}) do
            local h=foe(E.ENTITY_HORF,320,y,10)
            if (seed-1)//4%2==1 then h.rate,h.offset=45,seed*3+y end
        end
    elseif scene=="shell" or scene=="host-edge" then
        local e
        if scene=="shell" then
            -- A single covered enemy, observed on floor 3 of 9MG0 STXY.
            limit=240
            p.Position=Vector(394+rand()*12,287)
            for i=6,10,2 do rock(i,4) end
            e=foe(E.ENTITY_HOST,195,287,3.5)
        else
            -- KFJF NEYQ, t8601. Mirror both axes and vary speed and approach.
            -- In the observed left aisle y=279 failed CheckLine, y=280 passed.
            local n=seed-1
            local sx,sy=n%2==0 and 1 or -1,n//2%2==0 and 1 or -1
            p.MoveSpeed=({1.4,1,0.75,1.75})[1+n//4%4]
            p.Position=Vector(320-82*sx,280-(n//16%2==0 and 14 or 1)*sy)
            for _,j in ipairs({2,3,4,5,6}) do
                rock(4,j) rock(10,j)
                if j~=4 then rock(7,j) end
                if j==2 or j==6 then rock(6,j) rock(8,j) end
            end
            e=foe(E.ENTITY_HOST,320+38*sx,280-18*sy,14)
            e.edge=function(v) return (v.X-320)*sx<=-40 and (v.Y-280)*sy<0 end
        end
        function r:CheckLine(a,b,mode)
            assert(mode==0 and a.X==e.Position.X and a.Y==e.Position.Y)
            if e.edge and e.edge(b) then return false end
            for k=1,15 do
                if not free(self,a.X+(b.X-a.X)*k/16,a.Y+(b.Y-a.Y)*k/16,2) then return false end
            end
            return true
        end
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
                if e.open>0 then
                    e.open=e.open-1
                    if e.open==0 and e.edge then e.ready=t+45 end
                elseif t>=(e.ready or 1) and dx*dx+dy*dy<170^2 and r:CheckLine(e.Position,p.Position,0) then
                    e.open=e.edge and 50 or 26
                end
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
        if focus and (sx~=0 or sy~=0) then dirX,dirY=sx,sy end
        local v=p.Velocity
        step(p,c,r,legacy)
        if not defend and (sx~=0 or sy~=0) and p.FireDelay<=0 then
            p.FireDelay=p.MaxFireDelay+1
            shots=shots+(two and 2 or 1)
            local driftX,driftY=0.42*v.X,0.42*v.Y
            if not legacy then
                -- Fit to velocity samples at cooldown reset and the preceding tick.
                driftX,driftY=0.54*v.X+0.66*p.Velocity.X,0.54*v.Y+0.66*p.Velocity.Y
                if sx*driftX<0 then driftX=0 end
                if sy*driftY<0 then driftY=0 end
            end
            for eye=1,(two and 2 or 1) do
                local offset=two and not focus and (eye==1 and 5 or -5) or 0
                tears[#tears+1]={x=x-sy*offset,y=y+sx*offset,dx=10*sx+driftX,dy=10*sy+driftY,life=25}
            end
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
            if focus then
                -- A direction change repositions the stream. Do not award
                -- hits on a fictitious chord between the old and new axes.
                local d=10*p.ShotSpeed*(25-b.life)
                b.x,b.y=x+dirX*d,y+dirY*d
                b.dx,b.dy=dx+dirX*10*p.ShotSpeed,dy+dirY*10*p.ShotSpeed
            end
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

local explore=dofile(TEST_ROOT.."/bench/explore.lua")
local cgwc=dofile(TEST_ROOT.."/bench/cgwc.lua")
local eye=dofile(TEST_ROOT.."/bench/eye.lua")
local mechanics=dofile(TEST_ROOT.."/bench/mechanics.lua")
local charge=dofile(TEST_ROOT.."/bench/charge.lua")
local choice=dofile(TEST_ROOT.."/bench/choice.lua")
local coast=dofile(TEST_ROOT.."/bench/coast.lua")
local bundle=dofile(TEST_ROOT.."/bench/bundle.lua")
local finish=dofile(TEST_ROOT.."/bench/finish.lua")
local curtain=dofile(TEST_ROOT.."/bench/curtain.lua")
local charm=dofile(TEST_ROOT.."/bench/charm.lua")
local sky=dofile(TEST_ROOT.."/bench/sky.lua")
local twin=dofile(TEST_ROOT.."/bench/twin.lua")
local escape=dofile(TEST_ROOT.."/bench/escape.lua")
local blocked=dofile(TEST_ROOT.."/bench/blocked.lua")
local islands=dofile(TEST_ROOT.."/bench/islands.lua")
local bridge=dofile(TEST_ROOT.."/bench/bridge.lua")
local maw=dofile(TEST_ROOT.."/bench/maw.lua")
local bossPass=dofile(TEST_ROOT.."/bench/boss_pass.lua")
local rider=dofile(TEST_ROOT.."/bench/rider.lua")
local approach=dofile(TEST_ROOT.."/bench/approach.lua")
local puff=dofile(TEST_ROOT.."/bench/puff.lua")
local pressure=dofile(TEST_ROOT.."/bench/pressure.lua")
local laneFight=dofile(TEST_ROOT.."/bench/lane_fight.lua")
local bends=dofile(TEST_ROOT.."/bench/bends.lua")
local gallery=dofile(TEST_ROOT.."/bench/gallery.lua")
local gush=dofile(TEST_ROOT.."/bench/gush.lua")
local worm=dofile(TEST_ROOT.."/bench/worm.lua")
local steering=dofile(TEST_ROOT.."/bench/steering.lua")
local windup=dofile(TEST_ROOT.."/bench/windup.lua")
local angel=dofile(TEST_ROOT.."/bench/angel.lua")
local twins=dofile(TEST_ROOT.."/bench/twins.lua")
local chain=dofile(TEST_ROOT.."/bench/chain.lua")
local dash=dofile(TEST_ROOT.."/bench/dash.lua")
local impact=dofile(TEST_ROOT.."/bench/impact.lua")
local rooms={entrance="boss-entry",spikes="staggered",["spikes-back"]="staggered",
    patrol="L-patrol",hunter="plate",shell="pillars",["host-edge"]="1.19"}
return function(scene,seed,trace,legacy)
    if pressure[scene] then return pressure[scene](scene,seed,trace) end
    if scene=="rider" then return rider(seed,trace) end
    if scene=="puff" then return puff(seed,trace) end
    if scene=="spike-loop" then return spikeLoop(seed,trace) end
    if scene=="lane-fight" then return laneFight(seed,trace) end
    local pass=bossPass(scene,seed,trace) or approach(scene,seed,trace)
    if pass then return pass end
    if escape[scene] then return escape[scene](seed,trace) end
    if scene=="blocked" then return blocked(seed,trace) end
    if scene=="islands" then return islands(seed,trace) end
    if scene=="bridge" then return bridge(seed,trace) end
    if scene:sub(1,4)=="maw-" then return maw(seed,trace,scene) end
    if scene=="bends" then return bends(seed,trace) end
    if scene=="gallery" then return gallery(seed,trace) end
    if scene=="gush" then return gush(seed,trace) end
    if scene=="worm" then return worm(seed,trace) end
    if scene=="steering" or scene=="crowd" then return steering(seed,trace,scene=="crowd") end
    if scene=="windup" then return windup(seed,trace) end
    if scene=="angel" then return angel(seed,trace) end
    if scene=="chain" or scene=="push" then return chain(seed,trace,scene=="push") end
    if scene=="twins-entry" then return twins(seed,trace,"approach") end
    if scene=="twins-pulse" then return twins(seed,trace,"pulse") end
    if scene=="twins-slide" then return twins(seed,trace,"offset") end
    if scene=="twins-60" then return twins(seed,trace,"endurance") end
    if scene=="twins" or scene=="twins-long" then return twins(seed,trace,scene=="twins-long") end
    if scene=="dash" then return dash(seed,trace) end
    if impact[scene] then return impact[scene](seed,trace) end
    if scene=="choice" then return choice(seed,trace) end
    if scene=="coast" then return coast(seed,trace) end
    if scene=="bundle" then return bundle(seed,trace,legacy,simulate) end
    if scene=="finish" then return finish(seed,trace) end
    if scene=="curtain" then return curtain(seed,trace) end
    if scene=="charm" then return charm(seed,trace) end
    if scene=="sky" then return sky(seed,trace) end
    if scene=="twin" then return twin(seed,trace) end
    if scene=="volley" then
        local n,build=(seed-1)//4,(seed-1)%4
        local kind=({"pursuit","swarm","sidestep"})[n//8%3+1]
        local row=simulate(kind,6001+n%8+8*(n//24),trace,legacy,nil,build)
        row.seed,row.room,row.loadout=seed,kind,({"base","20/20","tractor","20/20 + tractor"})[build+1]
        return row
    end
    if scene=="charge" then return charge(seed,trace) end
    if scene=="guts" or scene=="bloat" then return mechanics(scene,seed,trace) end
    if scene=="eye" then return eye(seed,trace) end
    if scene=="gemini" or scene=="monstro2" or scene=="landing" or scene=="reinforcements" or scene=="recovery" then
        return cgwc(scene,seed,trace)
    end
    if scene=="spike-lab" or scene=="key-lab" or scene=="lanes" then
        return explore(scene,seed,trace,spikes,budget)
    end
    if scene=="gear" then
        -- Identical geometry, initial phase and enemies for each three-way trial.
        local n=(seed-1)//3
        local build=(seed-1)%3
        local kind=n//12%2==0 and "pursuit" or "swarm"
        local row=simulate(kind,4001+n%12+12*(n//24),trace,legacy,build)
        row.seed,row.room,row.loadout=seed,kind,({"standard","delay-7","damage-7"})[build+1]
        return row
    end
    local row=simulate(scene,seed,trace,legacy)
    row.room=rooms[scene] or "open"
    if scene=="alcove" then row.room="1.347" end
    row.loadout="standard"
    if scene=="cover" then row.room="gap-"..(1+seed%7) end
    if scene=="budget" then
        row.room=row.phase==2 and "upper-rock" or "lower-rock"
        row.loadout="keys-"..row.variant.."+bomb-1"
    end
    return row
end
