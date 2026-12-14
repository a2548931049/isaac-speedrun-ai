-- R1GH 1P28, 1.10006. Can the player leave an existing red puddle
-- before protection expires and still shoot its temporarily charmed owner?
-- Fixed target and persistent pool for this short window; no boss AI.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
return function(seed,trace)
    local n=seed-1
    local side,vertical=n%2==0 and 1 or -1,n//2%2==0 and 1 or -1
    local speed=({0.85,1,1.3})[n//4%3+1]
    local tilt=n//12%2==0 and 0 or 30
    local close=n//24%2==0
    local ai,p,r,l=Pilot.new(cfg),fakePlayer(),fakeRoom(),fakeLevel()
    world.room,world.level,world.p=r,l,p
    r.clear,l.stage=false,6
    p.items[CollectibleType.COLLECTIBLE_VENUS]=true
    p.MoveSpeed,p.Position=speed,Vector(320+side*160,280+vertical*116)
    local x,y=p.Position.X,p.Position.Y
    local brain=fakeEntity(EntityType.ENTITY_BRAIN,x-side*108,y-vertical*tilt)
    brain.HasEntityFlags=function(_,flag) return flag==EntityFlag.FLAG_CHARM end
    local pool=fakeEntity(EntityType.ENTITY_EFFECT,x+side*(close and 3 or 14),y+vertical*6)
    pool.Variant,pool.SpawnerType,pool.SpawnerEntity=EffectVariant.CREEP_RED,brain.Type,brain
    pool.Size,pool.Scale,pool.ToEffect=24.6,1,function(self) return self end
    world.entities={brain,pool}
    move.refresh(r)
    local left,contact,shots,hit=0,nil,0,false
    p.GetDamageCooldown=function() return left end
    for t=1,45 do
        left=math.max(0,2*(15-t))
        world.time,r.frame=t,400+t
        local c=ai:tick(Game(),p)
        local sx,sy=c.sx or 0,c.sy or 0
        local u,v=p.Position.X,p.Position.Y
        if (p.FireDelay or 0)<=0 and (sx~=0 or sy~=0) then
            shots,p.FireDelay=shots+1,11
            local dx,dy=brain.Position.X-u,brain.Position.Y-v
            -- Record an aligned shot, without assuming damage or a kill.
            hit=hit or dx*sx+dy*sy>0 and math.abs(dx*sy-dy*sx)<=brain.Size+5
        end
        p.FireDelay=math.max(0,(p.FireDelay or 0)-1)
        move.step(p,c,r)
        local distance=(p.Position.X-pool.Position.X)^2+(p.Position.Y-pool.Position.Y)^2
        if left==0 and distance<pool.Size^2 then contact=contact or t end
        if trace then print(t,c.action,u,v,math.sqrt(distance),shots,contact) end
    end
    return {seed=seed,speed=speed,room="1.10006",loadout="Venus",phase=tilt,
        mutation=(close and "center" or "edge").." mirror "..n%4,ticks=45,
        clear=hit,reason=not hit and "no_aim" or nil,damage=contact and 1 or 0,
        shots=shots,hits=0,contact=contact}
end
