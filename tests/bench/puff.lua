-- Sensitivity check for a Fatty pushing a hopping enemy and the player
-- together. The pulse frame is observed. Radius and impulse are varied
-- assumptions, not engine constants. Evaluate contact with all real bodies.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local E=EntityType
local min,max,sqrt=math.min,math.max,math.sqrt
local function self(e) return e end
local function sprite(e) return e.anim end
local function frame(e) return e.frame end
local function no() return false end
return function(seed,trace)
    local state,n=seed*7919+39,seed-1
    local function rand()
        state=state*48271%2147483647
        return state/2147483647
    end
    local sx,sy=n%2==0 and 1 or -1,n//2%2==0 and 1 or -1
    local function pos(x,y) return Vector(320+sx*(x-320),280+sy*(y-280)) end
    local function vel(x,y) return Vector(sx*x,sy*y) end
    local p,r,l,ai=fakePlayer(),fakeRoom(),fakeLevel(),Pilot.new(cfg)
    local actors={}
    world.p,world.room,world.level,world.paused,world.entities=p,r,l,false,actors
    r.clear=false
    r:put(7+6*sx,4-3*sy,GridEntityType.GRID_ROCK,GridCollisionClass.COLLISION_SOLID)
    move.refresh(r)
    p.Position=pos(475+rand()*46,151+rand()*25)
    p.Velocity,p.MoveSpeed=vel(rand()*4-1,rand()*3-1.8),({0.8,1,1.2})[1+n//4%3]
    p.FireDelay=n%11
    local function actor(kind,x,y,anim)
        local e=fakeEntity(kind,0,0)
        e.InitSeed,e.Size,e.HitPoints=101+#actors,13,20
        e.GetSprite,e.GetAnimation,e.GetFrame,e.ToNPC=self,sprite,frame,self
        e.Position,e.TargetPosition,e.V1=pos(x,y),Vector(0,0),Vector(0,0)
        e.anim,e.frame=anim,1
        actors[#actors+1]=e
        return e
    end
    local f=actor(E.ENTITY_FATTY,437+rand()*38,262+rand()*24,"AttackHori")
    local g=actor(E.ENTITY_HOPPER,507+rand()*18,218+rand()*30,"Hop")
    g.TargetPosition,g.Velocity=pos(480,200),vel(-4,-4)
    local fire=actor(E.ENTITY_FIREPLACE,440,160,"Flickering")
    local flame=actor(E.ENTITY_FIREPLACE,560,200,"Flickering")
    fire.IsActiveEnemy,flame.IsActiveEnemy=no,no
    fire.CanShutDoors,flame.CanShutDoors=no,no
    local start=10+n//3%6
    local nextHop=13+n//5%6
    local radius,force=121+rand()*18,12+rand()*5
    local function shove(e)
        local u,v=e.Position.X-f.Position.X,e.Position.Y-f.Position.Y
        local d=sqrt(u*u+v*v)
        if d>radius then return end
        local k=force/max(1,d)
        e.Velocity=Vector(e.Velocity.X+k*u,e.Velocity.Y+k*v)
    end
    local gap,contact,shots=math.huge,nil,0
    for t=1,36 do
        local x,y=p.Position.X,p.Position.Y
        world.time,r.frame=t,t+72
        f.frame=t
        g.frame=t>=nextHop and t-nextHop+1 or min(25,start+t-1)
        if t==nextHop then
            local px,py=320+sx*(x-320),280+sy*(y-280)
            g.TargetPosition=pos(max(440,min(520,40*math.floor(px/40+0.5))),
                max(160,min(400,40*math.floor(py/40+0.5))))
        end
        local c=ai:tick(Game(),p)
        if p.FireDelay<=0 and ((c.sx or 0)~=0 or (c.sy or 0)~=0) then
            p.FireDelay,shots=p.MaxFireDelay+1,shots+1
        end
        p.FireDelay=max(0,p.FireDelay-1)
        move.step(p,c,r)
        for _,e in ipairs(actors) do
            local u,v=e.Position.X,e.Position.Y
            local dx,dy=0,0
            if e==g then
                local k=g.frame<4 and 0.0035 or 0.035
                dx,dy=g.Velocity.X*0.7+k*(g.TargetPosition.X-u),g.Velocity.Y*0.7+k*(g.TargetPosition.Y-v)
                if not move.free(r,u+dx,v,e.Size) then dx=0 end
                if not move.free(r,u+dx,v+dy,e.Size) then dy=0 end
                e.Position,e.Velocity=Vector(u+dx,v+dy),Vector(dx,dy)
            end
            local rx,ry=x-u,y-v
            local vx,vy=p.Position.X-x-dx,p.Position.Y-y-dy
            local k=min(1,max(0,-(rx*vx+ry*vy)/max(1e-8,vx*vx+vy*vy)))
            gap=min(gap,sqrt((rx+k*vx)^2+(ry+k*vy)^2)-p.Size-e.Size)
            if gap<0 then contact=contact or t end
        end
        if t==21 then shove(p) shove(g) end
        if trace then print(t,x,y,p.Velocity.X,p.Velocity.Y,g.Position.X,g.Position.Y,gap) end
    end
    return {seed=seed,room="1.681",speed=p.MoveSpeed,phase=nextHop,radius=radius,drift=force,
        ticks=36,clear=true,damage=contact and 1 or 0,contact=contact,gap=gap,shots=shots,hits=0}
end
