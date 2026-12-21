-- Both actors have already crossed the entrance of a one-tile dead
-- end. Let the Globin re-aim, let ordinary tears hit it, and stop at
-- the first overlap or lethal shot. A tie counts against the player.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local max,min,sqrt=math.max,math.min,math.sqrt
local function distance(x,y,dx,dy)
    local t=max(0,min(1,-(x*dx+y*dy)/max(1e-8,dx*dx+dy*dy)))
    return sqrt((x+dx*t)^2+(y+dy*t)^2)
end

return function(seed,trace)
    local n,state=seed-1,seed*5099+41
    local function rand()
        state=state*48271%2147483647
        return state/2147483647
    end
    local tx,ty=({1,0,-1,0})[n%4+1],({0,1,0,-1})[n%4+1]
    local function vector(u,v) return Vector(tx*u-ty*v,ty*u+tx*v) end
    local function position(u,v) return Vector(320+tx*u-ty*v,280+ty*u+tx*v) end
    local p,r,l,ai=fakePlayer(),fakeRoom(),fakeLevel(),Pilot.new(cfg)
    local function pit(u,v)
        r:put(7+tx*u-ty*v,4+ty*u+tx*v,GridEntityType.GRID_PIT,GridCollisionClass.COLLISION_PIT)
    end
    for i=-2,1 do pit(i,1) pit(i,-1) end
    pit(2,0)
    move.refresh(r)
    local start=-85+25*rand()
    local separation=35+56*rand()
    local speed=3.7+0.8*rand()
    local recoil=n//12%2==0 and 0 or 5
    p.Position,p.Velocity=position(start+separation,18*rand()-9),vector(rand()*3,rand()*2-1)
    p.MoveSpeed,p.FireDelay=({0.8,1,1.2})[1+n//4%3],n//24%11
    local e=fakeEntity(EntityType.ENTITY_GLOBIN,0,0)
    e.Size,e.HitPoints=13,n//264%2==0 and 6 or 9
    e.Position,e.Velocity=position(start,12*rand()-6),vector(speed,0)
    r.clear=false
    world.p,world.room,world.level,world.entities,world.paused=p,r,l,{e},false
    assert(move.free(r,p.Position.X,p.Position.Y,p.Size) and move.free(r,e.Position.X,e.Position.Y,e.Size))
    local tears={}
    local result={seed=seed,room="1.1188",speed=p.MoveSpeed,phase=p.FireDelay,drift=recoil,
        shots=0,hits=0,gap=math.huge,damage=0,clear=false}
    for t=1,60 do
        world.time,r.frame,e.FrameCount=t,t+60,t+35
        local x,y,v=p.Position.X,p.Position.Y,p.Velocity
        local u,w=e.Position.X,e.Position.Y
        local c=ai:tick(Game(),p)
        move.step(p,c,r)
        local sx,sy=c.sx or 0,c.sy or 0
        if p.FireDelay<=0 and (sx~=0 or sy~=0) then
            local a,b=0.54*v.X+0.66*p.Velocity.X,0.54*v.Y+0.66*p.Velocity.Y
            if sx*a<0 then a=0 end
            if sy*b<0 then b=0 end
            tears[#tears+1]={x=x,y=y,vx=10*sx+a,vy=10*sy+b,life=25}
            result.shots,p.FireDelay=result.shots+1,p.MaxFireDelay+1
        end
        p.FireDelay=max(0,p.FireDelay-1)
        local k=0.55*speed/max(1,sqrt((x-u)^2+(y-w)^2))
        local dx,dy=0.45*e.Velocity.X+k*(x-u),0.45*e.Velocity.Y+k*(y-w)
        if not move.free(r,u+dx,w,e.Size) then dx=0 end
        if not move.free(r,u+dx,w+dy,e.Size) then dy=0 end
        e.Position,e.Velocity=Vector(u+dx,w+dy),Vector(dx,dy)
        result.ticks=t
        result.gap=min(result.gap,distance(x-u,y-w,p.Position.X-x-dx,p.Position.Y-y-dy)-p.Size-e.Size)
        if trace then print(t,x,y,u,w,result.gap,e.HitPoints) end
        if result.gap<0 then result.contact,result.damage=t,1 break end
        for j=#tears,1,-1 do
            local z=tears[j]
            local hit=distance(z.x-u,z.y-w,z.vx-dx,z.vy-dy)<e.Size+5
            z.x,z.y,z.life=z.x+z.vx,z.y+z.vy,z.life-1
            if hit then
                e.HitPoints,result.hits=e.HitPoints-p.Damage,result.hits+1
                if recoil>0 then e.Velocity=vector(-recoil,0) end
                table.remove(tears,j)
            elseif z.life==0 or not move.free(r,z.x,z.y,2) then table.remove(tears,j) end
        end
        if e.HitPoints<=0 then result.clear=true break end
    end
    return result
end
