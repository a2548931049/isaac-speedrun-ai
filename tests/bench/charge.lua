-- Bumbino, GEX2 DPP0 t71..t86. Rotate the sampled straight charge
-- around the room centre, keeping the player's retreat near a wall.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local offsets={-5.4,-2.7,-0.8,0.5,1.5,2.1,2.6,1.8,0.8,0.2,-0.3,-0.6,19.1,43,67,90}
return function(seed,trace)
    local n=seed-1
    local dir=({{0,1,"Down"},{0,-1,"Up"},{1,0,"Right"},{-1,0,"Left"}})[1+n%4]
    local dx,dy=dir[1],dir[2]
    local speed=({0.8,1,1.3})[1+n//4%3]
    local drift=(n//12%3-1)*1.5
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.paused=p,r,l,false
    r.clear,r.kind,r.blocks=false,RoomType.ROOM_BOSS,{}
    local function pos(d) return Vector(320+dx*d,280+dy*d) end
    p.Position,p.Velocity,p.MoveSpeed,p.FireDelay=pos(100),Vector(dx-dy*drift,dy+dx*drift),speed,0
    local boss=fakeEntity(EntityType.ENTITY_BUMBINO,320,280)
    boss.GetSprite,boss.ToNPC=function(self) return self end,function(self) return self end
    boss.GetAnimation=function() return dir[3].."Charge" end
    boss.GetFrame=function(self) return self.frame end
    boss.Size,boss.HitPoints,boss.IsBoss=30,480,function() return true end
    world.entities={boss}
    local ai,contact,shots=Pilot.new(cfg),nil,0
    for t,d in ipairs(offsets) do
        local v=t==1 and 3.9 or d-offsets[t-1]
        local distance=t<=12 and 120.8 or 10
        world.time,r.frame=t,t+70
        boss.frame,boss.Position,boss.Velocity=t,pos(d),Vector(v*dx,v*dy)
        boss.V1=Vector(distance*dx,distance*dy)
        if (p.Position.X-boss.Position.X)^2+(p.Position.Y-boss.Position.Y)^2<(p.Size+boss.Size)^2 then
            contact=contact or t
        end
        local c=ai:tick(Game(),p)
        if p.FireDelay<=0 and ((c.sx or 0)~=0 or (c.sy or 0)~=0) then
            shots,p.FireDelay=shots+1,p.MaxFireDelay+1
        end
        p.FireDelay=math.max(0,p.FireDelay-1)
        if trace then print(t,p.Position.X,p.Position.Y,c.action,contact) end
        move.step(p,c,r)
    end
    return {seed=seed,speed=speed,room=dir[3],drift=drift,ticks=#offsets,clear=true,
        damage=contact and 1 or 0,contact=contact,shots=shots,hits=0}
end
