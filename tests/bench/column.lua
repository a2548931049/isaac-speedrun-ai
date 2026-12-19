local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local min,max,abs=math.min,math.max,math.abs
-- A launch-position diagnostic only. No beam width or duration is assumed.
return function(seed,trace)
    local n=seed-1
    local side=n%2==0 and 1 or -1
    local speed=({0.8,1,1.3})[1+n//2%3]
    local vx=({3,5,7})[1+n//6%3]
    local offset=({-36,0,36,72})[1+n//18%4]
    local delay=({15,18,21})[1+n//72%3]
    local drift=n//216%2==0 and -2.25 or 2.25
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    r.clear,r.blocks,r.kind=false,{},RoomType.ROOM_BOSS
    local x=320-side*95
    local boss=fakeEntity(EntityType.ENTITY_THE_HAUNT,x,170)
    boss.InitSeed,boss.Size,boss.HitPoints=101,26,180
    boss.GetSprite,boss.IsBoss=function(self) return self end,function() return true end
    boss.GetAnimation=function() return "LaserNoSkin" end
    boss.GetFrame=function(self) return self.FrameCount end
    boss.TargetPosition=Vector(0,0)
    p.Position,p.Velocity,p.MoveSpeed,p.FireDelay=Vector(x+side*offset,300),Vector(side*drift,0),speed,0
    world.p,world.room,world.level,world.paused,world.entities=p,r,l,false,{boss}
    local ai,shots=Pilot.new(cfg),0
    for t=1,delay-1 do
        world.time,r.frame,boss.FrameCount=t,t+70,t
        boss.Position,boss.Velocity=Vector(x+side*vx*(t-1),170),Vector(side*vx,0)
        local c=ai:tick(Game(),p)
        if p.FireDelay<=0 and ((c.sx or 0)~=0 or (c.sy or 0)~=0) then shots,p.FireDelay=shots+1,11 end
        p.FireDelay=max(0,p.FireDelay-1)
        move.step(p,c,r)
        if trace then print(t,p.Position.X,boss.Position.X,c.mx,c.my) end
    end
    return {gap=abs(p.Position.X-boss.Position.X),shots=shots,delta=p.Position.Y-boss.Position.Y}
end
