local Sense = {}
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
    [V.CREEP_RED]=1, [V.CREEP_GREEN]=1, [V.CREEP_YELLOW]=1, [V.CREEP_BLACK]=0.4,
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
    local reach = p.r + r + 25 + 14*s.build.moveSpeed + 18 * max(speed,obj.newSpeed or 0)
    if kind == "beam" or kind == "ring" or x*x + y*y <= reach*reach then
        s.hazards[#s.hazards+1] = obj
        if kind=="shot" or kind=="beam" or kind=="ring" then s.incoming=true end
        if kind == "beam" or kind == "ring" or (kind == "shot" and x*x+y*y < max(142,10*(speed+s.build.moveSpeed))^2)
            or (x*x + y*y < (p.r + r + 22)^2 and (kind == "body" or kind == "blast" or kind == "pool")) then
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

local function enemy(s, e)
    if friendly(e) then return end
    local t = e.Type
    if t==E.ENTITY_MOVABLE_TNT then
        local h=sample(e)
        s.tnt[#s.tnt+1]=h
        danger(s,h,"slot",max(18,h.r),2)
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
    if t==E.ENTITY_MOM and e.Variant==10 then
        local sprite=e:GetSprite()
        if sprite:IsPlaying("Stomp") and sprite:GetFrame()<39 then
            -- The foot has a fixed shadow before it gains collision.
            local landing=sample(e)
            landing.vx,landing.vy=0,0
            danger(s,landing,"landing",max(55,landing.r+10),2)
            if sprite:GetFrame()>=1 and sprite:GetFrame()<=5 then s.stomp=landing end
            if (s.p.x-landing.x)^2+(s.p.y-landing.y)^2<90^2 then s.urgent=true end
            prefire=sprite:GetFrame()>=14 and sprite:GetFrame()<=27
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
    if not e:IsActiveEnemy(false) then return end
    local f = sample(e)
    if s.recording then f.probeKey=tostring(GetPtrHash(e)).."/"..f.id end
    if s.attackWindows and t==E.ENTITY_EYE and f.variant==0 and f.sub==0 then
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
    elseif t==E.ENTITY_VIS then
        local sprite,npc=e:GetSprite(),e:ToNPC()
        local frame=sprite:GetFrame()
        if sprite:GetAnimation():find("Attack") and frame<52 and npc then
            -- Vis locks its firing axis before the beam exists. The first
            -- damaging frame was 29 in the Repentance attack animations.
            local vx,vy=npc.V1.X,npc.V1.Y
            local length=sqrt(vx*vx+vy*vy)
            if length>0.5 then
                local h={x=f.x,y=f.y,vx=0,vy=0,dx=vx*1320/length,dy=vy*1320/length,
                    len2=1320^2,turn=0,safeFor=max(0,24-frame)}
                danger(s,h,"beam",21,1.6)
            end
        end
    end
    f.prefire=prefire
    f.hp, f.boss, f.priority = e.HitPoints, e:IsBoss(), shooters[t] or 0
    f.spawner=spawners[t]
    -- A leaper can already be landing at the player's former position
    -- while its collision is still switched off. Reserve that spot early.
    if t == E.ENTITY_LEAPER or t == E.ENTITY_HOPPER or t == E.ENTITY_MONSTRO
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
                local radius=anim=="Hop" and 16 or max(37,f.r+13)
                danger(s,{x=pos.X,y=pos.Y,vx=0,vy=0},"landing",radius,1.25)
                if (pos.X-s.p.x)^2+(pos.Y-s.p.y)^2 < (radius+s.p.r+16)^2 then s.urgent=true end
            end
        end
    end
    f.boom = t == E.ENTITY_BOOMFLY or t == E.ENTITY_TICKING_SPIDER or t == E.ENTITY_FLY_BOMB
    f.chaser = t==E.ENTITY_GLOBIN or t==E.ENTITY_BLACK_GLOBIN or t==E.ENTITY_CHARGER
        or t==E.ENTITY_CHARGER_L2 or t==E.ENTITY_LUST or t==E.ENTITY_MAW or t==E.ENTITY_GAPER
        or t==E.ENTITY_SPIDER or t==E.ENTITY_ATTACKFLY or t==E.ENTITY_LEECH
    f.knight = t == E.ENTITY_KNIGHT or t == E.ENTITY_FLOATING_KNIGHT or t == E.ENTITY_MASK_OF_INFAMY
    f.d = sqrt((f.x-s.p.x)^2 + (f.y-s.p.y)^2)
    f.collides = e.EntityCollisionClass ~= EntityCollisionClass.ENTCOLL_NONE
    if t==E.ENTITY_GEMINI and f.variant==0 and f.collides then s.gemini=f end
    f.targetable = e:IsVulnerableEnemy() and not e:IsInvincible() and not e:HasMortalDamage() and f.collides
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
        danger(s,f,"body",min(82,f.r), f.chaser and 1.55 or 1)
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
            local lead=bloat and 3 or 5
            local hit={x=x,y=y,vx=0,vy=0,safeFor=max(0,t-lead),expires=t+lead,sourceId=h.id}
            h.impact,h.airTime=hit,t
            if not bloat and t>=6 and t<=30 and (s.p.x-x)^2+(s.p.y-y)^2<(125+14*s.build.moveSpeed)^2 then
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
    if p:HasProjectileFlags(ProjectileFlags.CHANGE_VELOCITY_AFTER_TIMEOUT) and p.ChangeTimeout>e.FrameCount then
        h.changeIn,h.newSpeed=p.ChangeTimeout-e.FrameCount,p.ChangeVelocity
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
        -- In 1.7.9b both side rays have a -35 visual offset included in
        -- the endpoint, despite being locked to exactly 0 or 180 degrees.
        if s.attackWindows and e.SpawnerType==E.ENTITY_PEEP and e.SpawnerVariant==1
            and e.Variant==1 and not l.IsActiveRotating and l.AngleDegrees
            and l.AngleDegrees%180==0 and e.PositionOffset
            and math.abs(h.dy-e.PositionOffset.Y)<0.5 then h.dy=0 end
        h.len2 = max(1,h.dx*h.dx+h.dy*h.dy)
        h.turn = l.IsActiveRotating and math.rad(l.RotationSpd) or 0
        h.delay = l.RotationDelay
        danger(s,h,"beam",max(6,min(h.r,28)))
    end
end

local function effect(s,e)
    local v = e.Variant
    if v==V.CRACK_THE_SKY and s.attackWindows then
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
        danger(s,h,"pool",max(h.r,14*e:ToEffect().Scale),creep[v])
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
        if not e:IsDead() then
            if t == E.ENTITY_PROJECTILE then projectile(s,e)
            elseif t == E.ENTITY_LASER then laser(s,e)
            elseif t == E.ENTITY_EFFECT then effect(s,e)
            elseif t == E.ENTITY_PICKUP then pickup(s,e)
            elseif t == E.ENTITY_SLOT then danger(s,sample(e),"slot",18,2)
            elseif t == E.ENTITY_BOMB and not b.immune then
                local bomb = e:ToBomb()
                local h = sample(e)
                h.age, h.fetus = e.FrameCount, bomb.IsFetus
                if h.variant==BombVariant.BOMB_SUPERTROLL then
                    h.hunter=true
                    h.d2=(h.x-s.p.x)^2+(h.y-s.p.y)^2
                    if h.d2<255^2 and (not s.hunter or h.d2<s.hunter.d2) then
                        s.hunter,s.urgent=h,true
                    end
                end
                s.bombs[#s.bombs+1] = h
                danger(s,h,"blast",max(68,80*bomb.RadiusMultiplier), h.fetus and 0.75 or 1.5)
            elseif t == E.ENTITY_TEAR and b.kind == "ludo" and e:ToTear():HasTearFlags(TearFlags.TEAR_LUDOVICO) then
                s.cursor = sample(e)
            elseif t==E.ENTITY_TEAR and watchTnt and not b.immune then
                s.tears=s.tears or {}
                s.tears[#s.tears+1]=sample(e)
            elseif t == E.ENTITY_KNIFE and b.kind=="knife" and e.Variant==0 and e:ToKnife():IsFlying() then
                s.knifeFlying=true
            elseif t == E.ENTITY_FAMILIAR and b.character == PlayerType.PLAYER_LILITH
                and e.Variant == FamiliarVariant.INCUBUS then s.origin = sample(e)
            elseif t >= 10 and t < E.ENTITY_EFFECT then enemy(s,e) end
        end
    end
    -- Input can stop during Mom's introductory animation. Leave the
    -- doorway sideways instead of coasting directly into the first stomp.
    if s.mom and not s.stomp and s.frame<=8 and s.roomType==RoomType.ROOM_BOSS then
        danger(s,{x=320,y=280,vx=0,vy=0},"landing",56,1.6)
    end
    return s
end
return Sense
