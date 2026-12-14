-- Repentance 1.7.9b. Scripted attacks and a measured Guts orbit. Collision
-- checks here use the simulated player, never the pilot's predictions.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local E,G,K=EntityType,GridEntityType,GridCollisionClass
local abs,max=math.abs,math.max

local function start(speed)
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.entities,world.paused=p,r,l,{},false
    p.MoveSpeed,p.FireDelay,r.clear,r.blocks=speed,0,false,{}
    return p,r,l,Pilot.new(cfg)
end

local function npc(t,x,y)
    local e=fakeEntity(t,x,y)
    e.ToNPC,e.GetSprite=function(self) return self end,function(self) return self end
    e.GetAnimation=function(self) return self.anim end
    e.GetFrame=function(self) return self.frame end
    return e
end

local function advance(p,r,ai,t)
    world.time,r.frame=t,t+40
    local c=ai:tick(Game(),p)
    local fire=p.FireDelay<1 and ((c.sx or 0)~=0 or (c.sy or 0)~=0)
    if fire then p.FireDelay=p.FireDelay+p.MaxFireDelay+1 end
    p.FireDelay=max(0,p.FireDelay-1)
    move.step(p,c,r)
    if fire then return c end
end

local function bloat(seed,trace)
    local n=seed-1
    local speed=({0.8,1,1.3})[1+n//6%3]
    local mode=n%3
    local side=n//3%2==0 and 1 or -1
    local drift=n//18%3-1
    local p,r,l,ai=start(speed)
    l.stage,r.kind=5,RoomType.ROOM_BOSS
    local boss=npc(E.ENTITY_PEEP,320,280)
    boss.Variant,boss.SubType,boss.Size,boss.HitPoints=1,1,27,450
    boss.IsBoss=function() return true end
    boss.TargetPosition=Vector(0,0)
    local jump=mode==2
    local anim=({"AttackAlt01","AttackAlt02","JumpDown"})[mode+1]
    if mode==0 then
        p.Position,p.Velocity=Vector(320+side*12,400),Vector(drift*side*1.5,0)
    elseif mode==1 then
        p.Position,p.Velocity=Vector(320+side*146,242),Vector(0,drift*1.5)
    else
        p.Position,p.Velocity=Vector(320+side*22,362),Vector(drift*side*1.5,0)
    end
    local contact,shots=nil,0
    local count=jump and 34 or 27
    for t=1,count do
        local x,y=p.Position.X,p.Position.Y
        world.entities={boss}
        boss.anim,boss.frame=anim,t
        if jump then
            boss.Position=Vector(320+side*max(0,29-t)*4,280)
            boss.Velocity=Vector(t<29 and -side*4 or 0,0)
            boss.EntityCollisionClass=t<29 and 0 or 4
            if t>=29 then
                -- Replicate the first small frame and the following growth.
                for _,off in ipairs({{0,74},{68,18},{-75,13},{-25,-65},{34,-54}}) do
                    local h=fakeEntity(E.ENTITY_EFFECT,320+side*off[1],280+off[2])
                    h.SpawnerType,h.SpawnerVariant,h.Variant=E.ENTITY_PEEP,1,EffectVariant.CREEP_GREEN
                    h.Size,h.Scale,h.FrameCount=t==29 and 1 or 40,1,t-29
                    h.ToEffect=function(self) return self end
                    world.entities[#world.entities+1]=h
                    if t>29 and (x-h.Position.X)^2+(y-h.Position.Y)^2<(40+p.Size)^2 then contact=contact or t end
                end
            end
        elseif t>=11 then
            for dir=-1,1,2 do
                local ox=320+dir*(mode==0 and 15 or 20)
                local beam=fakeEntity(E.ENTITY_LASER,ox,240)
                beam.Size,beam.Timeout,beam.Parent=16,50-t,boss
                beam.ToLaser=function(self) return self end
                beam.IsCircleLaser=function() return false end
                beam.GetEndPoint=function() return mode==0 and Vector(ox,440) or Vector(320+dir*280,205) end
                world.entities[#world.entities+1]=beam
                if mode==0 and y>=240 and abs(x-ox)<16+p.Size
                    or mode==1 and (x-ox)*dir>=0 and abs(y-240)<16+p.Size then
                    contact=contact or t
                end
            end
        end
        if boss.EntityCollisionClass~=0 and (x-320)^2+(y-280)^2<(p.Size+27)^2 then contact=contact or t end
        if advance(p,r,ai,t) then shots=shots+1 end
        if trace then print(t,x,y,anim,contact) end
    end
    return {seed=seed,speed=speed,room=anim,phase=mode,drift=drift,ticks=count,clear=true,
        damage=contact and 1 or 0,contact=contact,shots=shots,hits=0}
end

-- One half-turn from FSVV 37PN t102..136, rounded to 0.1. The second
-- half is mirrored. Use the recorded samples, not the forecast routine.
local orbit={
    {120,201.8},{123,199.7},{127.8,199},{133.7,199.1},{140.2,199.4},{147.1,199.7},
    {154.3,199.9},{161.5,200},{168.9,200.1},{176.3,200.1},{183.8,200},{191.3,200},
    {195.8,200},{198.6,203},{200,207.8},{200.5,213.6},{200.5,220.2},{200.4,227.1},
    {200.2,234.2},{200,241.5},{200,248.9},{200,256.3},{200,263.8},{200,271.2},
    {200,278.7},{200,286.2},{200,293.7},{200,301.2},{200,308.7},{200,316.2},
    {200,323.7},{200,331.2},{200,338.7},{200,346.2},{200,353.7},
}
local function sample(t,offset)
    local i=t%35
    local s=t%70<35 and 1 or -1
    local row=orbit[i+1]
    local function pos(x,y) return Vector(offset+160+s*(x-160),280+s*(y-280)) end
    local turn=i==0 or i==12
    local dir=i<12 and 1 or 0
    if s<0 then dir=dir+2 end
    local marker=turn and Vector(0,0) or (i<12 and pos(i<7 and 160 or 200,200)
        or pos(200,i<19 and 240 or i<24 and 280 or i<30 and 320 or 360))
    return pos(row[1],row[2]),marker,dir,turn and 1 or 0
end

local function guts(seed,trace)
    local n=seed-1
    local p,r,l,ai=start(1)
    l.stage=6
    local left=n%2==0
    p.Position=left and Vector(80,280) or Vector(320,160)
    local phase=(n//2%6)*6
    if n//12%2==1 then p.Damage,p.MaxFireDelay=2.8,6.3 end
    for _,col in ipairs({3,5,9,11}) do
        for row=3,5 do r:put(col,row,G.GRID_PIT,K.COLLISION_PIT) end
    end
    for _,col in ipairs({5,9}) do r:put(col,4,G.GRID_ROCK,K.COLLISION_SOLID) end
    move.refresh(r)
    local enemies,tears={},{}
    for i=0,3 do
        local e=npc(E.ENTITY_GUTS,160,200)
        e.anim,e.Size,e.HitPoints,e.InitSeed="Roll",13,25,571+i
        e.offset,e.phase=(i%2)*240+(i//2)*80,phase+(i//2)*35
        enemies[#enemies+1]=e
    end
    local contact,shots,hits,dry,peak=nil,0,0,0,0
    local limit=1300
    local function result(t)
        return {seed=seed,speed=1,room=left and "left" or "top",phase=phase,loadout="delay-"..(p.MaxFireDelay+1),
            ticks=t,clear=#enemies==0,timeout=#enemies>0,damage=contact and 1 or 0,contact=contact,
            shots=shots,hits=hits,peakDry=peak}
    end
    for t=1,limit do
        local x,y=p.Position.X,p.Position.Y
        for _,e in ipairs(enemies) do
            local at=t+e.phase
            e.Position,e.TargetPosition,e.I1,e.I2=sample(at,e.offset)
            local prev=sample(at-1,e.offset)
            e.Velocity=Vector(e.Position.X-prev.X,e.Position.Y-prev.Y)
            if (e.Position.X-x)^2+(e.Position.Y-y)^2<(13+p.Size)^2 then contact=contact or t end
        end
        dry=dry+1
        for i=#tears,1,-1 do
            local a=tears[i]
            a.x,a.y,a.age=a.x+a.vx,a.y+a.vy,a.age+1
            local tile=r.grids[math.floor((a.x-20)/40)+15*math.floor((a.y-100)/40)]
            if a.age>23 or a.x<60 or a.x>580 or a.y<140 or a.y>420 or tile and tile.collision==K.COLLISION_SOLID then
                table.remove(tears,i)
            else
                for j,e in ipairs(enemies) do
                    if (a.x-e.Position.X)^2+(a.y-e.Position.Y)^2<18^2 then
                        e.HitPoints=e.HitPoints-p.Damage
                        if e.HitPoints<=0 then table.remove(enemies,j) end
                        table.remove(tears,i)
                        hits,dry=hits+1,0
                        break
                    end
                end
            end
        end
        peak=max(peak,dry)
        if #enemies==0 then return result(t) end
        world.entities=enemies
        local vx,vy=p.Velocity.X,p.Velocity.Y
        local c=advance(p,r,ai,t)
        if c then
            local function speed(axis,before,after)
                local v=0.54*before+0.66*after
                return 10*axis+(axis*v>=0 and v or 0)
            end
            tears[#tears+1]={x=x,y=y,vx=speed(c.sx,vx,p.Velocity.X),vy=speed(c.sy,vy,p.Velocity.Y),age=0}
            shots=shots+1
        end
        if trace then print(t,x,y,shots,hits,dry,contact) end
    end
    return result(limit)
end
return function(name,seed,trace)
    if name=="bloat" then return bloat(seed,trace) end
    return guts(seed,trace)
end
