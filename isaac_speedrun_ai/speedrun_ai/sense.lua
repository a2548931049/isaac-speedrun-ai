local Sense = {}
local Forecast=include("speedrun_ai.forecast")
local E, V, K, F = EntityType, EffectVariant, PickupVariant, EntityFlag
local min, max, sqrt = math.min, math.max, math.sqrt
local shooters = {
    [E.ENTITY_HORF]=1, [E.ENTITY_BONY]=1, [E.ENTITY_PSY_HORF]=1, [E.ENTITY_VIS]=1,
    [E.ENTITY_CLOTTY]=1, [E.ENTITY_POOTER]=1, [E.ENTITY_EYE]=1, [E.ENTITY_SPITTY]=1,
    [E.ENTITY_HEART]=2, [E.ENTITY_HEART_OF_INFAMY]=2, [E.ENTITY_MOMS_HAND]=2,
    [E.ENTITY_HIVE]=3, [E.ENTITY_NEST]=3, [E.ENTITY_PORTAL]=4, [E.ENTITY_BOIL]=2,
    [E.ENTITY_MULLIGAN]=2, [E.ENTITY_BABY_LONG_LEGS]=2, [E.ENTITY_MOMS_HEART]=2,
    [E.ENTITY_MOM]=3, [E.ENTITY_CONJOINED_SPITTY]=2, [E.ENTITY_BLACK_BONY]=2,
    [E.ENTITY_GURGLE]=1, [E.ENTITY_SPLASHER]=1,
}
local spawners = {
    [E.ENTITY_CHUB]=true, [E.ENTITY_DUKE]=true, [E.ENTITY_GURDY]=true, [E.ENTITY_GATE]=true,
    [E.ENTITY_RAG_MAN]=true, [E.ENTITY_DINGA]=true, [E.ENTITY_SQUIRT]=true, [E.ENTITY_HIVE]=true,
    [E.ENTITY_BABY_LONG_LEGS]=true, [E.ENTITY_NEST]=true, [E.ENTITY_PORTAL]=true,
}
local creep = {
    [V.CREEP_RED]=1.55, [V.CREEP_GREEN]=1.55, [V.CREEP_YELLOW]=1.55, [V.CREEP_BLACK]=0.4,
    [V.CREEP_WHITE]=0.4, [V.CREEP_BROWN]=0.4, [V.CREEP_SLIPPERY_BROWN]=0.25,
}
local hostileEffects = {
    [V.HOT_BOMB_FIRE]=21, [V.FIRE_JET]=20, [V.FIRE_WAVE]=20, [V.BRIMSTONE_BALL]=23,
    [V.SPIKE]=16, [V.SHOCKWAVE]=18, [V.SHOCKWAVE_DIRECTIONAL]=18,
    [V.CRACKWAVE]=18, [V.MOM_FOOT_STOMP]=44, [V.ENEMY_BRIMSTONE_SWIRL]=35,
}

local function sample(e)
    local pos, vel = e.Position, e.Velocity
    return {
        x=pos.X, y=pos.Y, vx=vel.X, vy=vel.Y, r=max(2, e.Size),
        id=e.InitSeed, type=e.Type, variant=e.Variant, sub=e.SubType,
    }
end

local function friendly(e)
    if e:HasEntityFlags(F.FLAG_FRIENDLY) then return true end
    if not e:HasEntityFlags(F.FLAG_CHARM) then return false end
    -- Venus temporarily charms nearby enemies. R1GH 1P28: a charmed
    -- Brain still shut the doors, dealt contact damage and left red
    -- creep. Keep such blockers and their effects visible to the pilot.
    return e.Type<10 or e.Type>=E.ENTITY_EFFECT or not e:CanShutDoors()
end

local function fromPlayer(e)
    if e.SpawnerType == E.ENTITY_PLAYER or e.SpawnerType == E.ENTITY_FAMILIAR then return true end
    local parent = e.Parent or e.SpawnerEntity
    return parent and (parent.Type == E.ENTITY_PLAYER or parent.Type == E.ENTITY_FAMILIAR or friendly(parent))
end

local function danger(s, obj, kind, r, weight)
    obj.hazard, obj.r, obj.weight = kind, r, weight or 1
    local p = s.p
    local x, y = obj.x - p.x, obj.y - p.y
    local speed=sqrt(obj.vx^2+obj.vy^2)
    if obj.orbit then speed=max(speed,sqrt(obj.orbit.vx^2+obj.orbit.vy^2)) end
    local reach = p.r + r + 25 + 14*s.build.moveSpeed + 18 * max(speed,obj.newSpeed or 0)
    if kind == "beam" or kind == "ring" or x*x + y*y <= reach*reach then
        s.hazards[#s.hazards+1] = obj
        if kind=="shot" or kind=="beam" or kind=="ring" then s.incoming=true end
        if kind == "beam" or kind == "ring" or (kind == "shot" and x*x+y*y < max(142,10*(speed+s.build.moveSpeed))^2)
            or (x*x + y*y < (p.r + r + (not s.fight and kind == "body" and 62 or 22))^2 and (kind == "body" or kind == "blast" or kind == "pool")) then
            s.urgent = true
        end
    end
    if kind == "fire" or kind == "pool" or kind == "slot" or kind == "blast" or kind == "exit" then
        s.avoid[#s.avoid+1] = obj
    end
end

-- Bloat can deal damage on the very first frame that a laser exists.
-- The two animations commit to different pairs of rays ten updates earlier.
local function bloat(s,e,f)
    local sprite=e:GetSprite()
    local anim,frame=sprite:GetAnimation(),sprite:GetFrame()
    if not frame or frame<1 or e:HasMortalDamage() then return end
    local down=anim=="AttackAlt01"
    if (down or anim=="AttackAlt02") and frame<11 then
        for side=-1,1,2 do
            local h={x=f.x+side*(down and 15 or 20),y=f.y-40,vx=0,vy=0,
                dx=down and 0 or side*1320,dy=down and 1320 or 0,
                len2=1320^2,turn=0,safeFor=10-frame,expires=15-frame,sourceId=f.id}
            danger(s,h,"beam",16,1.6)
        end
    end
    -- TargetPosition stays at (0,0) during this descent. Motion is linear
    -- until collision and ten pools appear together at JumpDown frame 29.
    local air=anim=="JumpDown" and frame<29 and not f.collides
    local left=air and (29-frame) or 0
    if air then
        local x,y=f.x+left*f.vx,f.y+left*f.vy
        danger(s,{x=x,y=y,vx=0,vy=0,safeFor=max(0,left-2),sourceId=f.id},"landing",f.r+15,1.8)
    end
    if not (air or f.targetable) then return end
    if not s.bloat or s.bloat.d>f.d then
        -- A splash is a spacing preference, not a solid disc. Existing
        -- projectiles, walls and real pools still decide the escape route.
        local splash=not s.build.flying and (air or anim=="Attack02" and frame<=40)
        s.bloat={x=f.x+left*f.vx,y=f.y+left*f.vy,d=f.d,splash=splash,air=air,left=left}
    end
end

-- Bumbino brakes during Charge, then covers about 20-24 units per
-- update starting at frame 13. V1 changes to a short vector on launch.
local function bumbino(s,e,f)
    local sprite=e:GetSprite()
    local anim,frame=sprite:GetAnimation(),sprite:GetFrame()
    if not frame or frame<1 then return end
    if anim=="Swipe" or anim=="GroundSlam" then
        -- The swipe can reach the player before the body lunges. Keep
        -- the warning local in time so the recovery remains usable.
        local hit=anim=="Swipe" and 16 or 27
        if frame<=hit+3 then
            danger(s,{x=f.x,y=f.y,vx=0,vy=0,safeFor=max(0,hit-frame-3),
                expires=hit+4-frame,sourceId=f.id},"landing",anim=="Swipe" and 154 or 114,1.6)
            if f.d<185 and frame>=hit-14 then s.urgent=true end
        end
        return
    end
    if frame>12 or not anim:find("Charge") then return end
    local n=e:ToNPC()
    if not n or not n.V1 then return end
    local dx,dy=n.V1.X,n.V1.Y
    -- V1 can still point obliquely at the player. The actual charge
    -- follows the committed axis rather than that diagonal.
    if anim=="UpCharge" or anim=="DownCharge" then dx=0
    elseif math.abs(dx)>math.abs(dy) then dy=0 else return end
    local length=sqrt(dx*dx+dy*dy)
    if length<20 then return end
    local delay=12-frame
    local h={x=f.x,y=f.y,vx=0,vy=0,pathX={},pathY={},safeFor=delay,newSpeed=24,sourceId=f.id}
    for t=1,21 do
        local k=22*max(0,t-delay)/length
        h.pathX[t],h.pathY[t]=f.x+dx*k,f.y+dy*k
    end
    danger(s,h,"landing",f.r+8,1.8)
    if f.d<245 then s.urgent=true end
end

-- Cohort's TargetPosition is a unit bearing during Jump. In Q8KR 04LW
-- collision returned on frame 22, before the next input could help.
-- Integrate the observed acceleration, then the short braking slide.
local function cohort(s,e,f)
    local sprite=e:GetSprite()
    if sprite:GetAnimation()~="Jump" then return end
    local frame,dir=sprite:GetFrame(),e.TargetPosition
    if frame<7 or frame>=22 or not dir or e:HasMortalDamage() then return end
    local norm=dir.X^2+dir.Y^2
    if norm<0.9 or norm>1.1 then return end
    local x,y,vx,vy=f.x,f.y,f.vx,f.vy
    local h={x=x,y=y,vx=vx,vy=vy,pathX={},pathY={},sourceId=f.id,newSpeed=12,
        safeFor=max(0,20-frame),expires=28-frame}
    for t=1,21 do
        if frame+t<22 then
            vx,vy=0.9*vx+1.35*dir.X,0.9*vy+1.35*dir.Y
        else vx,vy=0.8*vx,0.8*vy end
        x,y=x+vx,y+vy
        h.pathX[t],h.pathY[t]=x,y
    end
    danger(s,h,"landing",f.r+9,1.8)
    local t=22-frame
    if (h.pathX[t]-s.p.x)^2+(h.pathY[t]-s.p.y)^2<(f.r+104)^2 then s.urgent=true end
end

-- Reserve the approach as well as the landing. Retain body collision
-- at its actual location, including during a mid-jump deflection.
local function hop(s,f,pos,frame)
    if not frame or frame<1 or frame>20 then return end
    local dx,dy=pos.X-f.x,pos.Y-f.y
    local dist=sqrt(dx*dx+dy*dy)
    if dist<32 or dist>340 then return end
    local h={x=f.x,y=f.y,vx=0,vy=0,sourceId=f.id,newSpeed=15,
        pathX={},pathY={},safeFor=max(0,4-frame)}
    if f.type==E.ENTITY_HOPPER then
        Forecast.hop(h,f,pos.X,pos.Y,frame)
    else
        local travel=0
        for t=1,21 do
            local age=frame+t
            travel=min(dist,travel+(age<=4 and 1 or age==5 and 8 or age==6 and 12 or 14))
            h.pathX[t],h.pathY[t]=f.x+dx*travel/dist,f.y+dy*travel/dist
        end
    end
    danger(s,h,"landing",h.r or f.r+9,1.5)
    if (f.x-s.p.x)^2+(f.y-s.p.y)^2<220^2 then s.chargeThreat,s.urgent=true,true end
end

-- Little Horn's moving pits have zero HP and don't report contact
-- damage. The fall is committed before the damage callback arrives.
-- An appearing pit already moves, even while collision is disabled.
local function pitfall(s,e)
    local sprite=e:GetSprite()
    local anim=sprite:GetAnimation()
    if anim=="Disappear" or (anim~="Appear" and e.EntityCollisionClass==EntityCollisionClass.ENTCOLL_NONE) then return end
    local h=sample(e)
    if anim=="Appear" then h.safeFor=max(0,9-sprite:GetFrame()) end
    h.grab=true
    local still=h.vx*h.vx+h.vy*h.vy<0.01
    danger(s,h,"pitfall",still and 26 or max(28,h.r),1.9)
    if still then s.avoid[#s.avoid+1]=h end
    if (h.x-s.p.x)^2+(h.y-s.p.y)^2<(h.r+16*s.build.moveSpeed+12*sqrt(h.vx^2+h.vy^2))^2 then
        s.urgent,s.incoming=true,true
    end
end

local function widow(s,e,f)
    local sp=e:GetSprite()
    if sp:GetAnimation()~="Jump" or e:HasMortalDamage() then return end
    local frame=sp:GetFrame()
    local n=e:ToNPC()
    if frame<1 or frame>=20 or not n or not n.V1 then return end
    local dx,dy=n.V1.X,n.V1.Y
    if dx*dx+dy*dy<1 or dx*dx+dy*dy>11^2 then return end
    local h=Forecast.jump(f,frame,dx,dy)
    danger(s,h,"landing",f.r+12,1.9)
    if (h.x-s.p.x)^2+(h.y-s.p.y)^2<(f.r+142)^2 then s.urgent,s.chargeThreat=true,true end
end

-- The Heart releases a cardinal volley on HeartAttack 13. At close
-- range the first damage can be one update after the shots appear.
-- Use the remaining wind-up for a sidestep. Replace the forecast
-- with live projectiles on release, including any missing directions.
local function heartVolley(s,e,f)
    local sp=e:GetSprite()
    if sp:GetAnimation()~="HeartAttack" or e:HasMortalDamage() then return end
    local left=13-sp:GetFrame()
    if left<=0 or left>12 then return end
    local x,y=f.x+2*f.vx,f.y+2*f.vy
    local dx,dy=s.p.x-x,s.p.y-y
    if dx*dx+dy*dy>270^2 then return end
    for i=1,4 do
        local vx=i==1 and 12 or i==2 and -12 or 0
        local vy=i==3 and 12 or i==4 and -12 or 0
        if vx*dx+vy*dy>=-840 then
            local h={x=x,y=y,vx=0,vy=0,sourceId=f.id,safeFor=left-1,newSpeed=12,pathX={},pathY={}}
            for t=1,21 do
                local d=max(0,t-left)
                h.pathX[t],h.pathY[t]=x+vx*d,y+vy*d
            end
            danger(s,h,"landing",9,1.6)
        end
    end
    if dx*dx+dy*dy<140^2 then s.urgent,s.chargeThreat=true,true end
end

-- Gurdy Jr. commits to a vector while still at rest. Estimate the
-- acceleration through Attack03Start, then allow for the slide.
local function charge(s,e,f)
    local sprite=e:GetSprite()
    local anim,frame=sprite:GetAnimation(),sprite:GetFrame()
    local a,drag,untilTick
    if f.type==E.ENTITY_GURGLING then
        -- V1 changes one tick before the animation. Retain the inertia
        -- across the turn from a walk perpendicular to the charge.
        local n=e:ToNPC()
        a=n and n.V1
        if not a or math.abs(a.X^2+a.Y^2-1.69)>0.2
            or not (anim:find("^Walk") or anim:find("^Charge")) then return end
        drag,untilTick=0.9,21
    else
        a=e.TargetPosition
        if anim~="Attack03Start" or not a or frame<1 or frame>10 or math.abs(a.X^2+a.Y^2-16)>1 then return end
        drag,untilTick=0.8,10-frame
    end
    local x,y,vx,vy=f.x,f.y,f.vx,f.vy
    f.pathX,f.pathY={},{}
    for t=1,21 do
        if t<=untilTick then vx,vy=drag*vx+a.X,drag*vy+a.Y
        else vx,vy=vx*0.97,vy*0.97 end
        x,y=x+vx,y+vy
        f.pathX[t],f.pathY[t]=x,y
    end
    f.newSpeed=18
    if (f.x-s.p.x)^2+(f.y-s.p.y)^2<250^2 then
        s.chargeThreat,s.urgent=true,true
    end
end

local function wallAttack(s,e)
    local sp=e:GetSprite()
    local anim=sp:GetAnimation()
    local lingering=e.Type==E.ENTITY_THE_THING and anim=="PutAway" and sp:GetFrame()<=12
    if (not anim:find("^Attack") and not lingering) or e:HasMortalDamage() then return end
    local n=e:ToNPC()
    if not n or not n.V1 then return end
    local h=sample(e)
    local dx,dy=s.p.x-h.x,s.p.y-h.y
    local horizontal=math.abs(n.V1.X)>math.abs(n.V1.Y)
    local length=e.Type==E.ENTITY_RAGE_CREEP and 1320 or 260
    if horizontal then h.dx,h.dy=0,dy>=0 and length or -length
    else h.dx,h.dy=dx>=0 and length or -length,0 end
    h.len2,h.turn,h.vx,h.vy=length^2,0,0,0
    h.safeFor=anim=="Attack" and max(0,14-sp:GetFrame()) or 0
    danger(s,h,"beam",23,1.5)
end

-- Famine backs up while winding up. Its current velocity points away
-- from the dash. Project a horizontal pass only after choosing a side.
local function rider(s,e,f)
    local sp=e:GetSprite()
    if sp:GetAnimation()~="AttackDashStart" then return end
    local frame=sp:GetFrame()
    if frame<8 or frame>=26 or math.abs(s.p.y-f.y)>115 then return end
    local dx=e.TargetPosition and e.TargetPosition.X-f.x or 0
    if math.abs(dx)<8 then dx=s.p.x-f.x end
    local delay=max(0,24-frame)
    local h={x=f.x,y=f.y,vx=0,vy=0,newSpeed=15,safeFor=delay,pathX={},pathY={},sourceId=f.id}
    for t=1,21 do
        h.pathX[t]=f.x+min(delay,t)*f.vx+(dx<0 and -14.4 or 14.4)*max(0,t-delay)
        h.pathY[t]=f.y
    end
    danger(s,h,"landing",f.r+11,1.8)
    if math.abs(s.p.x-f.x)<245 and frame>=14 then s.chargeThreat,s.urgent=true,true end
end

-- The Gate can fire before the first beam update. Stay off the cross
-- through its body until the actual rays have appeared.
local function gate(s,e,f)
    local sp=e:GetSprite()
    local anim,frame=sp:GetAnimation(),sp:GetFrame()
    if anim~="Charging" and not (anim=="Shooting" and frame<6) then return end
    local delay=anim=="Charging" and max(0,35-frame) or 0
    if delay>15 then return end
    for i=1,2 do
        local dx,dy=i==1 and 1320 or 0,i==2 and 1320 or 0
        danger(s,{x=f.x-dx,y=f.y-dy,vx=0,vy=0,dx=2*dx,dy=2*dy,len2=2640^2,
            safeFor=delay,turn=0,sourceId=f.id},"beam",20,1.6)
    end
end

local function enemy(s, e, room)
    if friendly(e) then return end
    local t = e.Type
    if t==E.ENTITY_GUSH then s.gush=true end
    if t==E.ENTITY_TARBOY then s.tarBoy=true end
    if t==E.ENTITY_MOVABLE_TNT then
        local h=sample(e)
        s.tnt[#s.tnt+1]=h
        danger(s,h,"slot",max(18,h.r),2)
        return
    end
    -- DV17 YXX7, 1.826. Suction holds the player on the previous spike
    -- if the solid mouth itself is chosen as a staging tile.
    if t==E.ENTITY_BROKEN_GAPING_MAW and e.EntityCollisionClass~=EntityCollisionClass.ENTCOLL_NONE then
        danger(s,sample(e),"slot",max(12,e.Size),2)
        return
    end
    if t==E.ENTITY_WALL_HUGGER then
        local h=sample(e)
        h.hazard,h.weight="patrol",1.8
        s.patrols[#s.patrols+1]=h
        s.hazards[#s.hazards+1]=h
        if (s.p.x-h.x)^2+(s.p.y-h.y)^2<88^2 then s.urgent=true end
        return
    end
    if t == E.ENTITY_FIREPLACE then
        if e.HitPoints > 1 then
            local fire = sample(e)
            s.fires[#s.fires+1] = fire
            danger(s,fire,"fire",15)
        end
        return
    end
    local prefire = false
    if t==E.ENTITY_MOM then
        s.mom=true
        if e.Variant==0 and (e.Position.X<90 or e.Position.X>550 or e.Position.Y<160 or e.Position.Y>400) then
            -- An apparently empty door can attack before its eye becomes
            -- vulnerable. Keep this space clear even while aiming elsewhere.
            local door = sample(e)
            door.vx,door.vy=0,0
            danger(s,door,"hand",68,1.6)
        end
    end
    if (t==E.ENTITY_MOM or (s.attackWindows and t==E.ENTITY_SATAN)) and e.Variant==10 then
        local sprite=e:GetSprite()
        local anim=sprite.GetAnimation and sprite:GetAnimation()
        if ((sprite.IsPlaying and sprite:IsPlaying("Stomp")) or (anim and anim:find("Stomp"))) and sprite:GetFrame()<42 then
            -- The foot has a fixed shadow before it gains collision.
            local landing=sample(e)
            landing.vx,landing.vy=0,0
            danger(s,landing,"landing",max(55,landing.r+10),2)
            if t==E.ENTITY_MOM then
                if sprite:GetFrame()>=1 and sprite:GetFrame()<=5 then s.stomp=landing end
                prefire=sprite:GetFrame()>=14 and sprite:GetFrame()<=27
            end
            if (s.p.x-landing.x)^2+(s.p.y-landing.y)^2<95^2 then s.urgent=true end
        end
    end
    if t==E.ENTITY_MOMS_HAND then
        local sprite=e:GetSprite()
        if sprite:GetAnimation()=="JumpDown" and sprite:GetFrame()>0 and sprite:GetFrame()<20 then
            -- The hand tracks at frame zero, then fixes its own position.
            -- TargetPosition is still (0,0) when the grab becomes active.
            local shadow=sample(e)
            shadow.vx,shadow.vy,shadow.grab=0,0,true
            shadow.safeFor=max(0,8-sprite:GetFrame())
            danger(s,shadow,"landing",max(40,shadow.r+17),2.2)
            if (s.p.x-shadow.x)^2+(s.p.y-shadow.y)^2<100^2 then s.urgent=true end
        end
    end
    if s.attackWindows and (t==E.ENTITY_THE_THING or t==E.ENTITY_RAGE_CREEP)
        and e.Variant==0 then wallAttack(s,e) end
    if not e:IsActiveEnemy(false) then return end
    local f = sample(e)
    if s.recording then f.probeKey=tostring(GetPtrHash(e)).."/"..f.id end
    if s.attackWindows and Forecast.needs(t,f.variant) and e.GetSprite
        and e.TargetPosition and not e:HasMortalDamage() then
        local sp,pos=e:GetSprite(),e.TargetPosition
        local npc=(t==E.ENTITY_WIDOW and f.variant==1 or t==E.ENTITY_GURGLING or t==E.ENTITY_CHUB)
            and e.ToNPC and e:ToNPC()
        local v=npc and npc.V1
        Forecast.observe(f,sp:GetAnimation(),sp:GetFrame(),pos.X,pos.Y,e.Parent~=nil,v and v.X,v and v.Y)
    end
    if s.attackWindows and t==E.ENTITY_FAMINE and f.variant==0 then
        rider(s,e,f)
    elseif s.attackWindows and t==E.ENTITY_GATE and f.variant==0 then
        gate(s,e,f)
    elseif s.attackWindows and t==E.ENTITY_STAIN and f.variant==0
        and e:GetSprite():GetAnimation()=="Dirt" and not e:HasMortalDamage() then
        -- Collision resumes before the emergence animation can be read.
        danger(s,{x=f.x,y=f.y,vx=f.vx*0.45,vy=f.vy*0.45,sourceId=f.id},"landing",f.r+11,1.6)
        if (f.x-s.p.x)^2+(f.y-s.p.y)^2<135^2 then s.urgent=true end
    elseif s.attackWindows and t==E.ENTITY_HEART and f.variant==0 then
        heartVolley(s,e,f)
    elseif s.attackWindows and ((t==E.ENTITY_GURDY_JR and f.variant==0)
        or (t==E.ENTITY_GURGLING and f.variant==1)) then
        charge(s,e,f)
    elseif s.attackWindows and t==E.ENTITY_WIDOW and f.variant==0 then
        widow(s,e,f)
    elseif s.attackWindows and t==E.ENTITY_PIN and f.variant==2 then
        -- The Frail can fire repeatedly while the animation stays at
        -- frame 1. The first observed laser still has a zero endpoint.
        local sp=e:GetSprite()
        local anim=sp:GetAnimation()
        if (anim:find("^Attack3Shoot") or anim=="Attack3Charge" and sp:GetFrame()>=8)
            and not e:HasMortalDamage() then
            if anim=="Attack3Charge" then f.windup=math.max(0,28-sp:GetFrame()) end
            s.frail=f
        end
    elseif s.attackWindows and t==E.ENTITY_EYE and f.variant==0 and f.sub==0 then
        -- Repentance 1.7.9b: the eye locks a bearing in degrees at Shoot
        -- onset. The first laser observation (frame 12) can already hurt.
        local sprite=e:GetSprite()
        if sprite:GetAnimation()=="Shoot" then
            local frame,npc=sprite:GetFrame(),e:ToNPC()
            local angle=npc and npc.V1 and npc.V1.X
            if frame>=1 and frame<12 and angle and math.abs(angle)<=360 then
                local a=math.rad(angle)
                local x,y=math.cos(a),math.sin(a)
                local left=12-frame
                local h={x=f.x+15*x,y=f.y+15*y,vx=0,vy=0,dx=x*1320,dy=y*1320,
                    len2=1320^2,turn=0,safeFor=max(0,left-2),expires=left+4,sourceId=f.id}
                danger(s,h,"beam",7,1.6)
            end
        end
    elseif t==E.ENTITY_VIS or (s.attackWindows and t==E.ENTITY_GLUTTONY and (f.variant==0 or f.variant==1)) then
        local sprite,npc=e:GetSprite(),e:ToNPC()
        local frame=sprite:GetFrame()
        local attack=sprite:GetAnimation()
        if (t==E.ENTITY_VIS and attack:find("Attack") or attack:find("^Attack01")) and frame<52 and npc then
            -- Vis locks its firing axis before the beam exists. The first
            -- damaging frame was 29 in the Repentance attack animations.
            local vx,vy=npc.V1.X,npc.V1.Y
            local length=sqrt(vx*vx+vy*vy)
            if length>0.5 then
                local h={x=f.x,y=f.y,vx=0,vy=0,dx=vx*1320/length,dy=vy*1320/length,
                    len2=1320^2,turn=0,safeFor=max(0,24-frame)}
                danger(s,h,"beam",21,1.6)
                if t==E.ENTITY_GLUTTONY and f.variant==1 then
                    local back={x=f.x,y=f.y,vx=0,vy=0,dx=-vx*1320/length,dy=-vy*1320/length,
                        len2=1320^2,turn=0,safeFor=max(0,24-frame)}
                    danger(s,back,"beam",21,1.6)
                end
            end
        end
    end
    f.prefire=prefire
    f.hp, f.boss, f.priority = e.HitPoints, e:IsBoss(), shooters[t] or 0
    f.spawner=spawners[t]
    -- A leaper can already be landing at the player's former position
    -- while its collision is still switched off. Reserve that spot early.
    if t == E.ENTITY_LEAPER or t == E.ENTITY_HOPPER or t == E.ENTITY_MONSTRO
        or (s.attackWindows and (t==E.ENTITY_MINISTRO or t==E.ENTITY_CAGE or t==E.ENTITY_ADVERSARY) and e.GetSprite)
        or t == E.ENTITY_MONSTRO2 or t == E.ENTITY_MEGA_FATTY or t==E.ENTITY_PEEP then
        local anim=e:GetSprite():GetAnimation()
        if t==E.ENTITY_MONSTRO and anim=="Walk" and e.EntityCollisionClass==EntityCollisionClass.ENTCOLL_NONE then
            -- Monstro's short hop is called Walk. During this animation
            -- collision vanishes until he drops roughly 90 units forward.
            local frame=e:GetSprite():GetFrame()
            local pos=e.TargetPosition
            if pos and pos.X>0 and pos.Y>0 then
                local dx,dy=pos.X-f.x,pos.Y-f.y
                local travel=min(1,max(0,25-frame)*5.8/max(1,sqrt(dx*dx+dy*dy)))
                local x,y=f.x+dx*travel,f.y+dy*travel
                danger(s,{x=x,y=y,vx=0,vy=0,safeFor=max(0,19-frame)},"landing",f.r+17,1.8)
                if (s.p.x-x)^2+(s.p.y-y)^2<(f.r+85)^2 then s.urgent=true end
            end
        end
        if anim:find("Jump") or anim:find("Land") or anim=="Hop" or anim:find("Grab") then
            local pos=e.TargetPosition
            if pos and pos.X>0 and pos.Y>0 then
                if s.attackWindows and t==E.ENTITY_MONSTRO2 and f.variant==0 and f.sub==1
                    and anim=="JumpDown" and e.EntityCollisionClass==EntityCollisionClass.ENTCOLL_NONE then
                    f.downFrame,f.landX,f.landY=e:GetSprite():GetFrame(),pos.X,pos.Y
                end
                if s.attackWindows and anim=="Hop" and ((t==E.ENTITY_HOPPER and f.variant<=1)
                    or t==E.ENTITY_LEAPER and f.variant==0) then
                    hop(s,f,pos,e:GetSprite():GetFrame())
                end
                local radius=anim=="Hop" and 16 or max(37,f.r+13)
                local landing={x=pos.X,y=pos.Y,vx=0,vy=0}
                -- A shadow can be crossed before impact. Treating it
                -- as already solid traps Isaac on the wall side of it.
                local descending=s.attackWindows and t==E.ENTITY_MONSTRO and f.variant==0 and anim=="JumpDown"
                if descending and e.EntityCollisionClass==EntityCollisionClass.ENTCOLL_NONE then
                    local frame=e:GetSprite():GetFrame()
                    if frame>=1 and frame<33 then
                        landing.left=33-frame
                        landing.safeFor=max(0,landing.left-4)
                        local d2=(s.p.x-pos.X)^2+(s.p.y-pos.Y)^2
                        if d2<(radius+52)^2 and (not s.descent or d2<s.descent.d2) then
                            landing.d2=d2
                            s.descent=landing
                        end
                    end
                end
                if not descending or e.EntityCollisionClass==EntityCollisionClass.ENTCOLL_NONE then
                    danger(s,landing,"landing",radius,1.25)
                end
                if (pos.X-s.p.x)^2+(pos.Y-s.p.y)^2 < (radius+s.p.r+16)^2 then s.urgent=true end
            end
        end
    end
    f.boom = t == E.ENTITY_BOOMFLY or t == E.ENTITY_TICKING_SPIDER or t == E.ENTITY_FLY_BOMB
    if s.attackWindows and not s.build.immune and e.ToNPC then
        local n=e:ToNPC()
        if n and n.GetChampionColorIdx and n:GetChampionColorIdx()==ChampionColor.BLACK then
            f.boom=true
        end
    end
    if s.attackWindows and t==E.ENTITY_LEECH and f.variant==2 then
        f.leech=true
        -- ZMHF V1LT t23364: the last hit can be followed by a blast.
        -- Allow for volleys in flight while Isaac starts turning.
        f.boom=f.hp<=3.05*s.build.damage*s.build.shots
    end
    f.chaser = t==E.ENTITY_GLOBIN or t==E.ENTITY_BLACK_GLOBIN or t==E.ENTITY_CHARGER
        or t==E.ENTITY_CHARGER_L2 or t==E.ENTITY_LUST or t==E.ENTITY_MAW or t==E.ENTITY_GAPER
        or t==E.ENTITY_SPIDER or t==E.ENTITY_ATTACKFLY or t==E.ENTITY_LEECH
    f.knight = t == E.ENTITY_KNIGHT or t == E.ENTITY_FLOATING_KNIGHT or t == E.ENTITY_MASK_OF_INFAMY
    f.d = sqrt((f.x-s.p.x)^2 + (f.y-s.p.y)^2)
    if s.attackWindows and t==E.ENTITY_BOIL and f.variant==0 and not s.build.melee and f.d<185 then
        local sp=e:GetSprite()
        if sp:GetAnimation()=="Shoot" and sp:GetFrame()<=14 then
            -- A volley may already overlap the player on its first
            -- moving frame. Leave the muzzle before the release.
            danger(s,{x=f.x,y=f.y,vx=0,vy=0,sourceId=f.id,
                safeFor=max(0,10-sp:GetFrame())},"landing",57,1.2)
            if f.d<120 then s.urgent,s.chargeThreat=true,true end
        end
    end
    f.collides = e.EntityCollisionClass ~= EntityCollisionClass.ENTCOLL_NONE
    if s.attackWindows and f.collides then
        if t==E.ENTITY_LITTLE_HORN and f.variant==0 and not s.build.melee and s.build.range>=135 then
            -- The first visible projectile can be just three updates
            -- from contact. Keep a turning lane before the throw.
            f.thrower=true
        end
        -- The ghost baby can fire on the first visible laser frame.
        -- Preserve the horizontal lane while chasing the main body.
        if t==E.ENTITY_GEMINI and f.variant==12 and not s.build.melee then
            local x,dx=f.x-1320,2640
            if math.abs(s.p.x-f.x)>=48 then
                local dir=s.p.x>=f.x and 1 or -1
                x,dx=f.x-dir*20,dir*1340
            end
            local h={x=x,y=f.y,dx=dx,dy=0,vx=0,vy=f.vy*0.45,sourceId=f.id,
                len2=dx*dx,turn=0,safeFor=4,expires=14}
            danger(s,h,"beam",19,0.38)
        end
        if t==E.ENTITY_BABY_PLUM and f.variant==0 and f.vx^2+f.vy^2>64 then
            -- A moving volley originates behind the bouncing boss.
            -- Allow time to leave its previous position between shots.
            local trail={x=f.x,y=f.y,vx=0,vy=0,sourceId=f.id,safeFor=2,expires=10}
            danger(s,trail,"landing",f.r+22,1.25)
            if f.d<142 then s.urgent,s.chargeThreat=true,true end
        end
        f.erratic=t==E.ENTITY_MASK or t==E.ENTITY_MASK_OF_INFAMY or t==E.ENTITY_PARA_BITE
            or t==E.ENTITY_HOMUNCULUS or (t==E.ENTITY_GLOBIN and f.variant==1)
            or (t==E.ENTITY_PEEP and f.variant==11) or (t==E.ENTITY_VIS and f.variant==22)
            or t==E.ENTITY_ARMYFLY or (t==E.ENTITY_ATTACKFLY and f.r>=15) or (t==E.ENTITY_LEAPER and f.variant==0)
            or (t==E.ENTITY_MRMAW and f.variant==1) or (t==E.ENTITY_LITTLE_HORN and f.variant==1)
            or (t==E.ENTITY_RAG_MEGA and f.variant==1) or (t==E.ENTITY_SPIDER and f.vx^2+f.vy^2>0.5)
            or (t==E.ENTITY_GURGLE and f.vx^2+f.vy^2>4)
            or (t==E.ENTITY_CAGE and f.vx^2+f.vy^2>36)
            or t==E.ENTITY_RING_OF_FLIES
            or t==E.ENTITY_MOTER
        if t==E.ENTITY_LITTLE_HORN and f.variant==1 and f.d<185 and not s.build.melee
            and (not s.orb or f.d<s.orb.d) then
            s.orb=f
        end
        f.crowds=f.erratic or t==E.ENTITY_FATTY or t==E.ENTITY_GURGLING
        if (t==E.ENTITY_DINGLE or t==E.ENTITY_SQUIRT) and f.variant<=1 and f.vx^2+f.vy^2>=7^2 then
            -- DVEJ Z9P1 / s47_15 / s48_09: multi-dashes accelerate up to 17.5 (22.7 on Red Champion).
            -- Keep the initial heading and project full dash speed.
            local speed=sqrt(f.vx^2+f.vy^2)
            local champ=t==E.ENTITY_DINGLE and f.sub==2
            local limit=max(speed,t==E.ENTITY_DINGLE and (champ and 22.8 or 17.6) or 17.0)
            local accel=champ and 1.25 or 0.8
            f.pathX,f.pathY={},{}
            local distance=0
            for step=1,21 do
                distance=distance+min(limit,speed+accel*step)
                f.pathX[step],f.pathY[step]=f.x+distance*f.vx/speed,f.y+distance*f.vy/speed
            end
            f.newSpeed=limit
            if f.d<(champ and 275 or 240) then s.urgent,s.chargeThreat=true,true end
        end
        if f.crowds and f.d<190 then s.needSpace=true end
        if t==E.ENTITY_MOMS_HEART and f.variant==1 and not s.build.melee then s.heart=f end
        if s.attackWindows and t==E.ENTITY_SATAN and f.variant==0 and not s.build.melee then s.satan=f end
    end
    if t==E.ENTITY_GEMINI and (f.variant<=2 or (s.attackWindows and (f.variant==10 or f.variant==11) and f.vx^2+f.vy^2>16))
        and f.collides and (not s.gemini or f.d<s.gemini.d) then
        s.gemini=f
    end
    if s.attackWindows and t==E.ENTITY_CHUB and f.collides then
        local anim=e:GetSprite():GetAnimation()
        if anim:find("^WalkNormal") or anim:find("^WalkAttack") then
            f.chargeHead=true
        end
    end
    if s.attackWindows and t==E.ENTITY_POKY and f.variant==1 then
        local n=e:ToNPC()
        if n and n.TargetPosition and n.V1 and n.V1.X>0 and n.V1.Y>0 then
            f.spikeDX,f.spikeDY=n.TargetPosition.X,n.TargetPosition.Y
        end
    end
    f.targetable = e:IsVulnerableEnemy() and not e:IsInvincible() and not e:HasMortalDamage() and f.collides
    -- A grazing line through a rock corner can pass the tear grid test
    -- while the closed Host cannot see Isaac. Query it from the NPC side.
    if t==E.ENTITY_HOST and f.variant==0 and not f.targetable then
        local origin=e.Position
        f.sees=function(x,y) return room:CheckLine(origin,Vector(x,y),0,0,false,false) end
    end
    if s.attackWindows and t==E.ENTITY_ETERNALFLY and f.variant==0 then
        local parent=e.Parent
        if parent and parent:Exists() and parent.Type==E.ENTITY_LEECH and parent.Variant==2 then
            local dx,dy=f.x-parent.Position.X,f.y-parent.Position.Y
            local vx,vy=parent.Velocity.X,parent.Velocity.Y
            if dx*dx+dy*dy<=64^2 and vx*vx+vy*vy<=20^2 then
                f.orbit={id=parent.InitSeed,dx=dx,dy=dy,vx=vx,vy=vy}
            end
        end
    end
    if s.attackWindows and t==E.ENTITY_COHORT and f.variant==0 and not f.collides then
        cohort(s,e,f)
    elseif s.attackWindows and t==E.ENTITY_PEEP and f.variant==1 and (f.sub==0 or f.sub==1) then
        bloat(s,e,f)
    elseif s.attackWindows and t==E.ENTITY_BUMBINO and f.variant==0 and f.sub==0 and f.collides then
        bumbino(s,e,f)
    elseif s.attackWindows and t==E.ENTITY_MOMS_DEAD_HAND and f.variant==0 and not f.targetable
        and f.d>6 and f.vx*f.vx+f.vy*f.vy<0.01 and not e:HasMortalDamage() then
        -- The shadow first follows the player at an offset of one unit.
        -- Once it stays behind, do not flank back across the impact point.
        danger(s,{x=f.x,y=f.y,vx=0,vy=0,sourceId=f.id},"landing",max(42,f.r+16),1.7)
        if f.d<100 then s.urgent=true end
    elseif s.attackWindows and t==E.ENTITY_GUTS and f.variant==0 and f.sub==0 and f.targetable then
        local n=e:ToNPC()
        if n and n.I1 and n.I1>=0 and n.I1<=3 and n.TargetPosition
            and (n.I2==0 or n.I2==1) and e:GetSprite():GetAnimation()=="Roll" then
            f.roll,f.braking=n.I1,n.I2==1
            f.markerX,f.markerY=n.TargetPosition.X,n.TargetPosition.Y
            s.rolling=true
        end
    elseif t==E.ENTITY_MONSTRO2 and e.Variant==0 then
        -- The first observation of his horizontal laser can already be
        -- the hit. Keep its firing lane in mind even when aiming at adds.
        if f.targetable then
            f.sideBeam=true
            if not s.laserBoss or f.d<s.laserBoss.d then s.laserBoss=f end
        elseif f.d<220 and not e:HasMortalDamage() then
            -- During short hops TargetPosition can be stale. Stop aligning
            -- for vertical fire and leave the observed line of approach.
            local speed=sqrt(f.vx*f.vx+f.vy*f.vy)
            local lead=min(11,70/max(1,speed))
            local landing={x=f.x+lead*f.vx,y=f.y+lead*f.vy,vx=0,vy=0,safeFor=4}
            danger(s,landing,"landing",max(46,f.r+16),1.6)
            if f.d<145 then s.urgent=true end
        end
    end
    if prefire and not s.build.risky and not s.build.melee then f.targetable=true end
    f.blocks = e:CanShutDoors()
    if f.blocks or (not s.clear and f.targetable) then
        s.fight = true
        if t==E.ENTITY_GURGLE or t==E.ENTITY_SPLASHER then s.lobber=true end
        if f.boss then s.boss = true end
        if t == E.ENTITY_MOM or t == E.ENTITY_MOMS_HEART then s.bibleTarget = true end
        s.foes[#s.foes+1] = f
        s.nearest = min(s.nearest, f.d)
    end
    if e.EntityCollisionClass ~= EntityCollisionClass.ENTCOLL_NONE and e.CollisionDamage > 0 then
        local heavy = f.chaser or (t==E.ENTITY_GEMINI and f.variant~=12) or t==E.ENTITY_ARMYFLY or t==E.ENTITY_RING_OF_FLIES
        danger(s,f,"body",min(82,f.r), heavy and 1.55 or 1)
    elseif s.attackWindows and t==E.ENTITY_STONEY and f.collides then
        -- s48_01: Stoney deals 0 contact damage yet physically shoves Isaac into shots.
        danger(s,f,"slot",f.r+2,2)
    elseif s.attackWindows and f.collides and (f.boom or t==E.ENTITY_MULLIGAN and (f.variant==0 or f.variant==2))
        and not s.build.immune and not s.build.melee and s.build.range>=120 then
        -- 3Y1G KWJ4: no contact hazard was reported before a point-blank
        -- burst. Reserve the possible blast even for harmless bodies.
        f.boom=true
        danger(s,{x=f.x,y=f.y,vx=f.vx,vy=f.vy,sourceId=f.id},"landing",83,1.15)
        if f.d<110 then s.urgent=true end
    end
end

-- Project the ground strike separately from the direct hit. The vertical
-- update was measured on Green Bloat. Use a wider time window on other
-- explosive arcs, and refresh it on every observation.
local function explosiveImpact(s,p,h,bloat)
    local z,v,a=p.Height,p.FallingSpeed,p.FallingAccel
    if not z or not v or not a or (v<=0 and a<=0) then return end
    if bloat and math.abs(a-1.02)>0.01 then return end
    for t=0,bloat and 20 or 40 do
        if z>=0 then
            local x,y=h.x+t*h.vx,h.y+t*h.vy
            local lead=bloat and 3 or 11
            local hit={x=x,y=y,vx=0,vy=0,safeFor=max(0,t-lead),expires=t+lead,sourceId=h.id}
            h.impact,h.airTime=hit,t
            if not bloat and t>=1 and t<=32 and (s.p.x-x)^2+(s.p.y-y)^2<(125+14*s.build.moveSpeed)^2 then
                s.strikes=s.strikes or {}
                hit.left=t
                s.strikes[#s.strikes+1]=hit
            end
            danger(s,hit,"landing",bloat and 80 or 88,1.6)
            if (s.p.x-x)^2+(s.p.y-y)^2<(115+7*s.build.moveSpeed)^2 then s.urgent=true end
            return
        end
        v=0.9*v+a+0.1
        z=z+v
    end
end

local function projectile(s, e)
    local p = e:ToProjectile()
    if p:HasProjectileFlags(ProjectileFlags.CANT_HIT_PLAYER) then return end
    local h = sample(e)
    local explosive = not s.build.immune and p:HasProjectileFlags(ProjectileFlags.EXPLODE)
    local smart = p:HasProjectileFlags(ProjectileFlags.SMART)
    h.accelerating=p:HasProjectileFlags(ProjectileFlags.ACCELERATE) or p:HasProjectileFlags(ProjectileFlags.DECELERATE)
    h.slowed=s.attackWindows and p:HasProjectileFlags(ProjectileFlags.SLOWED)
    if s.attackWindows and e.SpawnerType==E.ENTITY_MEGA_MAW then
        Forecast.projectile(h,e.SpawnerType,p.ProjectileFlags,e.FrameCount)
    end
    if s.attackWindows and e.FrameCount and p:HasProjectileFlags(ProjectileFlags.SINE_VELOCITY) then
        h.sineAge=e.FrameCount
        h.newSpeed=2*sqrt(h.vx^2+h.vy^2)
    end
    if p:HasProjectileFlags(ProjectileFlags.CHANGE_VELOCITY_AFTER_TIMEOUT) and p.ChangeTimeout>e.FrameCount then
        h.changeIn,h.newSpeed=p.ChangeTimeout-e.FrameCount,p.ChangeVelocity
    end
    if s.attackWindows and (p:HasProjectileFlags(ProjectileFlags.BLUE_FIRE_SPAWN)
        or p:HasProjectileFlags(ProjectileFlags.FIRE_SPAWN)) then
        -- A new fire can hurt on its spawn frame, before the next scan.
        h.r=max(h.r,17)
    end
    if s.attackWindows and not explosive and p.Height and p.Height< -48 and p.FallingAccel and p.FallingSpeed
        and not p:HasProjectileFlags(ProjectileFlags.ANY_HEIGHT_ENTITY_HIT) then
        -- High arcs and ceiling rockfalls pass above head height until descent.
        local z,v=p.Height,p.FallingSpeed
        for t=1,14 do
            v=0.9*v+p.FallingAccel+0.1
            z=z+v
            if z>=-44 then break end
            h.safeFor=t-1
        end
    elseif s.attackWindows and not explosive and e.EntityCollisionClass==EntityCollisionClass.ENTCOLL_NONE then
        h.safeFor=max(h.safeFor or 0,4)
    end
    danger(s,h,"shot",max(h.r,4) + (smart and 3 or 0) + (explosive and 13 or 0),explosive and 1.6 or 1)
    if s.attackWindows and explosive then
        local bloat=e.SpawnerType==E.ENTITY_PEEP and e.SpawnerVariant==1 and e.Variant==0
        explosiveImpact(s,p,h,bloat)
    end
end

local function laser(s,e)
    local l = e:ToLaser()
    if fromPlayer(e) or friendly(e) then
        if s.build.kind == "ludo" and l:IsCircleLaser() then s.cursor = sample(e) end
        return
    end
    local h = sample(e)
    if l.Timeout and l.Timeout>0 then h.expires=l.Timeout end
    if l:IsCircleLaser() then
        h.radius = l.Radius
        danger(s,h,"ring",max(6, min(h.r,16)))
    else
        -- Allow for the last damaging ticks while a beam fades.
        h.beamTimeout=l.Timeout
        if h.expires then h.expires=h.expires+3 end
        local endpoint = l:GetEndPoint()
        h.dx, h.dy = endpoint.X - h.x, endpoint.Y - h.y
        if s.attackWindows and endpoint.X==0 and endpoint.Y==0 and l.AngleDegrees and e.Variant==1 then
            local angle=math.rad(l.AngleDegrees)
            h.dx,h.dy=1320*math.cos(angle),1320*math.sin(angle)
        end
        -- Bloat and Vis side rays include the visual offset (-35 or
        -- -20) in the endpoint despite a 0 or 180 degree collision axis.
        local ghostRay=e.SpawnerType==E.ENTITY_GEMINI and e.SpawnerVariant==12
        if ghostRay then h.ghostLaser=true end
        local sideRay=(e.SpawnerType==E.ENTITY_PEEP and e.SpawnerVariant==1)
            or (e.SpawnerType==E.ENTITY_VIS and (e.SpawnerVariant==0 or e.SpawnerVariant==1))
            or (e.SpawnerType==E.ENTITY_GLUTTONY and (e.SpawnerVariant==0 or e.SpawnerVariant==1))
            or ghostRay
        if s.attackWindows and sideRay
            and e.Variant==1 and not l.IsActiveRotating and l.AngleDegrees
            and l.AngleDegrees%180==0 and e.PositionOffset
            and math.abs(h.dy-e.PositionOffset.Y)<0.5 then h.dy=0 end
        h.len2 = max(1,h.dx*h.dx+h.dy*h.dy)
        h.turn = l.IsActiveRotating and math.rad(l.RotationSpd) or 0
        h.delay = l.RotationDelay
        if s.attackWindows and e.Variant==1 and not l.IsActiveRotating
            and (not l.AngleDegrees or l.AngleDegrees%180==0)
            and (h.dy==0 or math.abs(h.dy+20)<0.5) then
            s.sideRays=s.sideRays or {}
            s.sideRays[#s.sideRays+1]=h
        end
        if s.attackWindows and e.SpawnerType==E.ENTITY_PIN and e.SpawnerVariant==2 then
            h.steered=true
            h.r=max(h.r,22)
        end
        danger(s,h,"beam",max(6,min(h.r,28)))
    end
end

local function effect(s,e)
    local v = e.Variant
    if v==V.BOMB_EXPLOSION and s.attackWindows and not s.build.immune and (e.FrameCount or 0)<=10 then
        local h=sample(e)
        h.vx,h.vy=0,0
        s.explosions=s.explosions or {}
        s.explosions[#s.explosions+1]=h
        danger(s,h,"blast",78,1.7)
        if (h.x-s.p.x)^2+(h.y-s.p.y)^2<155^2 then s.urgent,s.bombAlert=true,true end
    elseif v==V.CRACK_THE_SKY and s.attackWindows then
        -- 1000.19 is a floor strike, not the room exit or a line laser.
        -- Stay clear while the effect exists. Do not assume a fixed delay
        -- across subtypes, or dodge a friendly Holy Light proc.
        local parent=e.Parent or e.SpawnerEntity
        local origin,source=parent and parent.Type or 0,e.SpawnerType or 0
        local enemy=(source>=10 and source<E.ENTITY_EFFECT) or (origin>=10 and origin<E.ENTITY_EFFECT)
        local hostile=enemy and not friendly(e) and not fromPlayer(e)
        if s.recording then
            s.sky=s.sky or {}
            s.sky[#s.sky+1]={id=e.InitSeed,sub=e.SubType,age=e.FrameCount or 0,x=e.Position.X,y=e.Position.Y,
                size=e.Size,source=source,parent=origin,hostile=hostile}
        end
        if hostile then
            local h=sample(e)
            danger(s,h,"landing",max(18,h.r),1.6)
            if (h.x-s.p.x)^2+(h.y-s.p.y)^2<(s.p.r+h.r+8*s.build.moveSpeed)^2 then s.urgent=true end
        end
    elseif v == V.HEAVEN_LIGHT_DOOR then
        s.light = sample(e)
        danger(s,s.light,"exit",18,2)
    elseif v == V.OCCULT_TARGET or (v == V.TARGET and s.build.remote) then
        s.cursor = sample(e)
    elseif v == V.TARGET and not s.build.immune then
        danger(s,sample(e),"blast",77)
    elseif creep[v] and not s.build.flying and not fromPlayer(e) then
        local h = sample(e)
        -- Landing creep starts at size 1 and expands before the next
        -- decision. Only widen fresh hostile Bloat pools on the ground.
        if s.attackWindows and e.SpawnerType==E.ENTITY_PEEP and e.SpawnerVariant==1
            and e.FrameCount==0 and (v==V.CREEP_GREEN or v==V.CREEP_RED) then
            h.r=max(40,h.r)
        end
        h.r=max(h.r,14*e:ToEffect().Scale)
        if v==V.CREEP_BLACK and s.attackWindows then
            -- An effect may precede its owner in the engine's entity list.
            h.gush=e.SpawnerType==E.ENTITY_GUSH
            s.black=s.black or {}
            s.black[#s.black+1]=h
        else
            danger(s,h,"pool",h.r,creep[v])
            if s.attackWindows and e.SpawnerType==E.ENTITY_THE_THING and v==V.CREEP_RED
                and (e.FrameCount or 99)<=6 then
                h.creepAge=e.FrameCount or 0
                s.creepFront=s.creepFront or {}
                s.creepFront[#s.creepFront+1]=h
            end
        end
    elseif hostileEffects[v] and not fromPlayer(e) then
        danger(s,sample(e),"fire",hostileEffects[v])
    end
end

local function pickup(s,e)
    local p, h = e:ToPickup(), sample(e)
    h.price, h.wait, h.group = p.Price, p.Wait, p.OptionsPickupIndex
    if s.recording and h.variant==K.PICKUP_COLLECTIBLE then
        h.probeKey=tostring(GetPtrHash(e)).."/"..h.id
    end
    h.key = "p:" .. h.id .. ":" .. h.variant .. ":" .. h.sub
    if h.variant == K.PICKUP_BIGCHEST or h.variant == K.PICKUP_TROPHY then
        s.ending = h
        danger(s,h,"exit",18,2)
    elseif h.variant == K.PICKUP_COLLECTIBLE and h.sub == 0 then
        -- The item is gone but the pedestal still obstructs ground movement.
        if not s.build.flying then danger(s,h,"slot",11,1.5) end
        return
    else
        s.loot[#s.loot+1] = h
        if h.price == 0 and h.variant <= K.PICKUP_BOMB then s.freeLoot = s.freeLoot + 1 end
    end
end

function Sense.read(game, room, player, b, cfg, watchTnt)
    local level = game:GetLevel()
    local s = {
        p=sample(player), build=b, clear=room:IsClear(), roomType=room:GetType(),
        attackWindows=not cfg or cfg.attackWindows~=false,
        recording=cfg and cfg.logDecisions,
        frame=room:GetFrameCount(), stage=level:GetStage(), time=game:GetFrameCount(),
        blind=(level:GetCurses() & LevelCurse.CURSE_OF_BLIND) ~= 0,
        nearest=math.huge, foes={}, loot={}, hazards={}, fires={}, avoid={}, bombs={},tnt={},patrols={},
        fight=false, freeLoot=0, boss=false, urgent=false,
        mantle=player:GetEffects():HasCollectibleEffect(CollectibleType.COLLECTIBLE_HOLY_MANTLE),
    }
    s.p.inv = player:GetDamageCooldown()
    s.p.fireDelay = max(0,player.FireDelay or 0)
    for _,e in ipairs(Isaac.GetRoomEntities()) do
        local t = e.Type
        if t==E.ENTITY_PITFALL and (e.Variant==1 or e.Variant==2) and s.attackWindows and not friendly(e) then
            pitfall(s,e)
        elseif not e:IsDead() then
            if t == E.ENTITY_PROJECTILE then projectile(s,e)
            elseif t == E.ENTITY_LASER then laser(s,e)
            elseif t == E.ENTITY_EFFECT then effect(s,e)
            elseif t == E.ENTITY_PICKUP then pickup(s,e)
            elseif t == E.ENTITY_SLOT then danger(s,sample(e),"slot",18,2)
            elseif t == E.ENTITY_BOMB and (not b.immune or e.Variant==BombVariant.BOMB_HOT) then
                local bomb = e:ToBomb()
                local h = sample(e)
                h.age, h.fetus = e.FrameCount, bomb.IsFetus
                if s.attackWindows and h.variant==BombVariant.BOMB_HOT and not fromPlayer(e) then
                    -- KFW1 HP23: fire damage came from touching a moving
                    -- bomb. Explosion immunity alone doesn't rule it out.
                    local fire=sample(e)
                    danger(s,fire,"fire",max(16,fire.r),2.5)
                    if (fire.x-s.p.x)^2+(fire.y-s.p.y)^2<185^2 and fire.vx^2+fire.vy^2>4 then
                        s.urgent,s.incoming,s.chargeThreat=true,true,true
                    end
                end
                if h.variant==BombVariant.BOMB_SUPERTROLL then
                    h.hunter=true
                    h.d2=(h.x-s.p.x)^2+(h.y-s.p.y)^2
                    if h.d2<255^2 and (not s.hunter or h.d2<s.hunter.d2) then
                        s.hunter,s.urgent=h,true
                    end
                end
                if not b.immune then
                    s.bombs[#s.bombs+1] = h
                    danger(s,h,"blast",max(68,80*bomb.RadiusMultiplier), h.fetus and 0.75 or 1.5)
                end
            elseif t == E.ENTITY_TEAR and b.kind == "ludo" and e:ToTear():HasTearFlags(TearFlags.TEAR_LUDOVICO) then
                s.cursor = sample(e)
            elseif t==E.ENTITY_TEAR and watchTnt and not b.immune then
                s.tears=s.tears or {}
                s.tears[#s.tears+1]=sample(e)
            elseif t == E.ENTITY_KNIFE and b.kind=="knife" and e.Variant==0 and e:ToKnife():IsFlying() then
                s.knifeFlying=true
            elseif t == E.ENTITY_FAMILIAR and b.character == PlayerType.PLAYER_LILITH
                and e.Variant == FamiliarVariant.INCUBUS then s.origin = sample(e)
            elseif t >= 10 and t < E.ENTITY_EFFECT then enemy(s,e,room) end
        end
    end
    -- A Gush can cover an entire room in slowing terrain. Paying a hit
    -- penalty per overlapping patch makes standing against a wall cheaper
    -- than ever reaching a firing lane. Tar Boys can still attack through it.
    for _,h in ipairs(s.black or {}) do
        if (h.gush or s.gush) and not s.tarBoy then
            s.slows=s.slows or {}
            s.slows[#s.slows+1]=h
        else
            danger(s,h,"pool",h.r,creep[V.CREEP_BLACK])
        end
    end
    s.black=nil
    if s.creepFront and #s.creepFront>=2 then
        for _,head in ipairs(s.creepFront) do
            if head.creepAge<=2 then
                for _,prev in ipairs(s.creepFront) do
                    local dt=prev.creepAge-head.creepAge
                    if dt>=1 and dt<=3 then
                        local dx,dy=head.x-prev.x,head.y-prev.y
                        local d2=dx*dx+dy*dy
                        if d2>=25^2 and d2<=52^2 then
                            local sx=math.abs(dx)>math.abs(dy) and (dx>0 and 40 or -40) or 0
                            local sy=sx==0 and (dy>0 and 40 or -40) or 0
                            for k=1,3 do
                                local wx,wy=head.x+k*sx,head.y+k*sy
                                danger(s,{x=wx,y=wy,vx=0,vy=0,safeFor=max(0,2*k-2)},"landing",max(20,head.r),1.55)
                                if (wx-s.p.x)^2+(wy-s.p.y)^2<95^2 then s.urgent=true end
                            end
                            break
                        end
                    end
                end
            end
        end
    end
    s.creepFront=nil
    -- Q6JD 0ZR8: a double Vis keeps both side beams past Timeout=0.
    -- Where the angle isn't available, require the opposing pair and
    -- a common source at its midpoint before removing a render offset.
    if s.sideRays and #s.sideRays>=2 then
        for _,f in ipairs(s.foes) do
            if (f.type==E.ENTITY_VIS or f.type==E.ENTITY_GLUTTONY) and f.variant==1 then
                local left,right
                for _,ray in ipairs(s.sideRays) do
                    if math.abs(ray.y-f.y)<2 and math.abs(ray.x-f.x)<12 then
                        if ray.dx< -32 then left=ray elseif ray.dx>32 then right=ray end
                    end
                end
                if left and right and math.abs(left.dy-right.dy)<0.5 then
                    left.dy,left.len2,left.expires=0,left.dx^2,nil
                    right.dy,right.len2,right.expires=0,right.dx^2,nil
                end
            end
        end
    end
    -- Input can stop during Mom's introductory animation. Leave the
    -- doorway sideways instead of coasting directly into the first stomp.
    if s.mom and not s.stomp and s.frame<=8 and s.roomType==RoomType.ROOM_BOSS then
        danger(s,{x=320,y=280,vx=0,vy=0},"landing",56,1.6)
    end
    Forecast.bombs(s)
    return s
end
return Sense
