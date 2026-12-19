-- MDCS 4Y7R: 221.0 was closed at (320,280), with a clear line to
-- the player. Only a simulated impact can start an opening. No score
-- for pressing a direction without reaching the shell.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local E=EntityType
return function(seed,trace)
    local n=seed-1
    local speed=({1,0.8,1.55})[1+n//4%3]
    local delay=({14.3,7,22})[1+n//12%3]
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.paused=p,r,l,false
    r.clear,l.stage=false,8
    local worm=fakeEntity(E.ENTITY_COD_WORM,320,280)
    local opened,release=nil,0
    worm.IsVulnerableEnemy=function() return release>0 end
    worm.Size,worm.HitPoints=14,20
    world.entities={worm}
    p.CanFly,p.MoveSpeed,p.FireDelay,p.MaxFireDelay,p.Damage=true,speed,0,delay-1,5.19
    local sx=n%2==0 and -1 or 1
    p.Position=Vector(320+128*sx,n//2%2==0 and 280 or 305)
    r.blocks={}
    local ai=Pilot.new(cfg)
    local shots,hits,tears=0,0,{}
    local function result(t)
        return {ticks=t,clear=worm.HitPoints<=0,timeout=worm.HitPoints>0,damage=0,
            shots=shots,hits=hits,room="1.187",seed=seed,speed=speed,variant=delay,opened=opened}
    end
    for t=1,300 do
        world.time,r.frame=t,100+t
        local c=ai:tick(Game(),p)
        if trace then print(t,p.Position.X,p.Position.Y,c.sx,c.sy,worm.HitPoints,release) end
        if p.FireDelay<1 and ((c.sx or 0)~=0 or (c.sy or 0)~=0) then
            shots=shots+1
            p.FireDelay=p.FireDelay+delay
            tears[#tears+1]={x=p.Position.X,y=p.Position.Y,dx=c.sx*10+p.Velocity.X,
                dy=c.sy*10+p.Velocity.Y,left=24}
        end
        release=math.max(0,release-1)
        p.FireDelay=math.max(0,p.FireDelay-1)
        move.step(p,c,r)
        for k=#tears,1,-1 do
            local b=tears[k]
            b.x,b.y,b.left=b.x+b.dx,b.y+b.dy,b.left-1
            if (b.x-320)^2+(b.y-280)^2<(worm.Size+5)^2 then
                if release==0 then
                    opened,release=opened or t,40
                else
                    hits=hits+1
                    worm.HitPoints=worm.HitPoints-p.Damage
                end
                table.remove(tears,k)
            elseif b.left<=0 then table.remove(tears,k) end
        end
        if worm.HitPoints<=0 then return result(t) end
    end
    return result(300)
end
