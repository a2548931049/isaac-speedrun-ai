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
    return e:HasEntityFlags(F.FLAG_FRIENDLY) or e:HasEntityFlags(F.FLAG_CHARM)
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
        if kind == "beam" or kind == "ring" or (kind == "shot" and x*x+y*y < max(142,10*(speed+s.build.moveSpeed))^2)
            or (x*x + y*y < (p.r + r + 22)^2 and (kind == "body" or kind == "blast" or kind == "pool")) then
            s.urgent = true
        end
    end
    if kind == "fire" or kind == "pool" or kind == "slot" or kind == "blast" or kind == "exit" then
        s.avoid[#s.avoid+1] = obj
    end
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
    if t==E.ENTITY_VIS then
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
    f.collides = e.EntityCollisionClass ~= EntityCollisionClass.ENTCOLL_NONE
    f.targetable = e:IsVulnerableEnemy() and not e:IsInvincible() and not e:HasMortalDamage() and f.collides
    if prefire and not s.build.risky and not s.build.melee then f.targetable=true end
    f.blocks = e:CanShutDoors()
    f.d = sqrt((f.x-s.p.x)^2 + (f.y-s.p.y)^2)
    if f.blocks or (not s.clear and f.targetable) then
        s.fight = true
        if f.boss then s.boss = true end
        if t == E.ENTITY_MOM or t == E.ENTITY_MOMS_HEART then s.bibleTarget = true end
        s.foes[#s.foes+1] = f
        s.nearest = min(s.nearest, f.d)
    end
    if e.EntityCollisionClass ~= EntityCollisionClass.ENTCOLL_NONE and e.CollisionDamage > 0 then
        danger(s,f,"body",min(82,f.r), f.chaser and 1.55 or 1)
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
        local endpoint = l:GetEndPoint()
        h.dx, h.dy = endpoint.X - h.x, endpoint.Y - h.y
        h.len2 = max(1,h.dx*h.dx+h.dy*h.dy)
        h.turn = l.IsActiveRotating and math.rad(l.RotationSpd) or 0
        h.delay = l.RotationDelay
        danger(s,h,"beam",max(6,min(h.r,28)))
    end
end

local function effect(s,e)
    local v = e.Variant
    if v == V.HEAVEN_LIGHT_DOOR then
        s.light = sample(e)
        danger(s,s.light,"exit",18,2)
    elseif v == V.OCCULT_TARGET or (v == V.TARGET and s.build.remote) then
        s.cursor = sample(e)
    elseif v == V.TARGET and not s.build.immune then
        danger(s,sample(e),"blast",77)
    elseif creep[v] and not s.build.flying and not fromPlayer(e) then
        local h = sample(e)
        danger(s,h,"pool",max(h.r,14*e:ToEffect().Scale),creep[v])
    elseif hostileEffects[v] and not fromPlayer(e) then
        danger(s,sample(e),"fire",hostileEffects[v])
    end
end

local function pickup(s,e)
    local p, h = e:ToPickup(), sample(e)
    h.price, h.wait, h.group = p.Price, p.Wait, p.OptionsPickupIndex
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

function Sense.read(game, room, player, b)
    local level = game:GetLevel()
    local s = {
        p=sample(player), build=b, clear=room:IsClear(), roomType=room:GetType(),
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
            elseif t == E.ENTITY_KNIFE and b.kind=="knife" and e.Variant==0 and e:ToKnife():IsFlying() then
                s.knifeFlying=true
            elseif t == E.ENTITY_FAMILIAR and b.character == PlayerType.PLAYER_LILITH
                and e.Variant == FamiliarVariant.INCUBUS then s.origin = sample(e)
            elseif t >= 10 and t < E.ENTITY_EFFECT then enemy(s,e) end
        end
    end
    return s
end
return Sense
