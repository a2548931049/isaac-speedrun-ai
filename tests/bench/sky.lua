-- Sensitivity test only. The simulator chooses the contact time and width,
-- and never exposes them to the controller. No full boss AI is simulated.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local E=EntityType
return function(seed,trace)
    local n=seed-1
    local mirror=n%2==1 and -1 or 1
    local wall=n//2%2==1
    local speed=({0.8,1,1.3})[n//4%3+1]
    local at=({7,10,13,16})[n//12%4+1]
    local y=wall and 155 or 280
    local ai,p,r,l=Pilot.new(cfg),fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level= p,r,l
    p.MoveSpeed,p.Position=speed,Vector(320-80*mirror,y)
    local boss=fakeEntity(E.ENTITY_ISAAC,320+80*mirror,y)
    boss.IsBoss=function() return true end
    boss.Size,boss.HitPoints=26,800
    local light=fakeEntity(E.ENTITY_EFFECT,p.Position.X,y)
    light.SpawnerType,light.Variant,light.SubType=E.ENTITY_ISAAC,EffectVariant.CRACK_THE_SKY,2
    r.clear,r.kind,l.stage=false,RoomType.ROOM_BOSS,10
    move.refresh(r)
    local shots,contact=0,nil
    for t=1,21 do
        world.entities=t<=at+1 and {boss,light} or {boss}
        world.time,r.frame,light.FrameCount=t,t+20,t-1
        local c=ai:tick(Game(),p)
        if (p.FireDelay or 0)<=0 and ((c.sx or 0)~=0 or (c.sy or 0)~=0) then
            shots,p.FireDelay=shots+1,11
        end
        p.FireDelay=math.max(0,(p.FireDelay or 0)-1)
        move.step(p,c,r)
        local d2=(p.Position.X-light.Position.X)^2+(p.Position.Y-light.Position.Y)^2
        if t>=at and t<=at+1 and d2<(15+p.Size)^2 then contact=contact or t end
        if trace then print(t,c.action,p.Position.X,p.Position.Y,math.sqrt(d2)) end
    end
    return {seed=seed,phase=at,room=wall and "edge" or "open",loadout="standard",ticks=21,
        clear=true,speed=speed,damage=contact and 1 or 0,contact=contact,shots=shots,hits=0}
end
