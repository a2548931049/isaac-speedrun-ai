-- A locked bearing, followed by a short, instantaneous ray. Keep the
-- shooters alive for the entire trial so that both pilots face the same shot.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local abs,sin,cos,pi=math.abs,math.sin,math.cos,math.pi

return function(seed,trace)
    local n=seed-1
    local angle=(n%8)*pi/4
    local speed=({0.8,1,1.3})[1+n//8%3]
    local drift=(n//24%3-1)*2
    local double=n//72%2==1
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.entities=p,r,l,{}
    r.clear,r.blocks,l.stage=false,{},8
    p.MoveSpeed,p.Velocity,p.FireDelay=speed,Vector(-sin(angle)*drift,cos(angle)*drift),0
    local ai,eyes=Pilot.new(cfg),{}
    local function add(a,start,d)
        local x,y=cos(a),sin(a)
        local e=fakeEntity(EntityType.ENTITY_EYE,320-d*x,280-d*y)
        e.InitSeed,e.Size,e.HitPoints=600+#eyes,13,20
        e.V1=Vector(math.deg(a)%360,0)
        e.ToNPC,e.GetSprite=function(self) return self end,function(self) return self end
        e.GetAnimation=function(self) return self.frame>=1 and self.frame<=19 and "Shoot" or "Eye Opened" end
        e.GetFrame=function(self) return self.frame end
        eyes[#eyes+1]={e=e,x=x,y=y,start=start}
    end
    add(angle,1,109)
    if double then add(angle+pi/2,1,115) end
    local contact,shots=nil,0
    for t=1,21 do
        world.time,r.frame,world.entities=t,t+30,{}
        local x,y=p.Position.X,p.Position.Y
        for _,eye in ipairs(eyes) do
            local e=eye.e
            e.frame=t-eye.start+1
            world.entities[#world.entities+1]=e
            local dx,dy=x-e.Position.X,y-e.Position.Y
            if dx*dx+dy*dy<(p.Size+e.Size)^2 then contact=contact or t end
            if e.frame>=12 and e.frame<=16 then
                -- Check the current position before asking for the next input.
                if dx*eye.x+dy*eye.y>=15 and abs(dx*eye.y-dy*eye.x)<p.Size+6 then
                    contact=contact or t
                end
                local b=fakeEntity(EntityType.ENTITY_LASER,e.Position.X+15*eye.x,e.Position.Y+15*eye.y)
                b.InitSeed,b.Size,b.Parent,b.Variant,b.Timeout=1000+e.InitSeed,6,e,2,16-e.frame
                b.ToLaser=function(self) return self end
                b.IsCircleLaser=function() return false end
                b.GetEndPoint=function() return Vector(320+400*eye.x,280+400*eye.y) end
                world.entities[#world.entities+1]=b
            end
        end
        local c=ai:tick(Game(),p)
        if ((c.sx or 0)~=0 or (c.sy or 0)~=0) and p.FireDelay<=0 then
            shots,p.FireDelay=shots+1,p.MaxFireDelay+1
        end
        p.FireDelay=math.max(0,p.FireDelay-1)
        move.step(p,c,r)
        if trace then print(t,x,y,c.action,contact) end
    end
    return {seed=seed,speed=speed,room=double and "two-eyes" or "eye",phase=n%8,drift=drift,
        ticks=21,clear=true,damage=contact and 1 or 0,contact=contact,shots=shots,hits=0}
end
