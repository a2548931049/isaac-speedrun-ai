-- One full horizontal pass, including the gap off screen, re-entry,
-- braking and the next shooting window. This is a movement and tear
-- test. No added minions, boss death, damage immunity or room clear.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local abs,min,max,sqrt=math.abs,math.min,math.max,math.sqrt

local function separation(x,y,dx,dy)
    local t=max(0,min(1,-(x*dx+y*dy)/max(1e-9,dx*dx+dy*dy)))
    return sqrt((x+t*dx)^2+(y+t*dy)^2)
end

return function(seed,trace)
    local n=seed-1
    local state=seed*3571+281
    local function rand()
        state=state*48271%2147483647
        return state/2147483647
    end
    local p,r,l,ai=fakePlayer(),fakeRoom(),fakeLevel(),Pilot.new(cfg)
    local sx,sy=n%2==0 and 1 or -1,n//2%2==0 and 1 or -1
    local origin=235+rand()*116
    local height=280+sy*(rand()*96)
    local player=min(562,origin+87+rand()*159)
    local function pos(x,y) return Vector(320+sx*(x-320),y) end
    p.Position=pos(player,max(152,min(408,height+rand()*130-65)))
    p.Velocity=Vector(sx*(rand()*4-2),rand()*4-2)
    p.FireDelay,p.MoveSpeed=n%11,({0.8,1,1.2})[n//4%3+1]
    r.clear,r.kind=false,RoomType.ROOM_BOSS
    for _,i in ipairs({{2,1},{1,2},{13,2},{1,6},{13,6},{12,7}}) do
        r:put(i[1],i[2],GridEntityType.GRID_ROCK,GridCollisionClass.COLLISION_SOLID)
    end
    move.refresh(r)
    if not move.free(r,p.Position.X,p.Position.Y,p.Size) then p.Position=pos(472,height) end
    local boss=fakeEntity(EntityType.ENTITY_FAMINE,320,height)
    boss.Position,boss.TargetPosition=pos(origin,height),pos(origin,height)
    boss.Size,boss.SubType,boss.HitPoints=25,1,240
    boss.IsBoss=function() return true end
    boss.GetSprite=function(self) return self end
    boss.GetAnimation=function(self) return self.anim end
    boss.GetFrame=function(self) return self.frame end
    world.p,world.room,world.level,world.entities,world.paused=p,r,l,{boss},false
    local start=9+n//12%15
    local release=start+23+n//180%3
    local vel=13.6+rand()*1.1
    local drift=rand()*1.6-0.8
    local recovery=release+57+n//7%6
    local shots,hits,tears,gap,contact,early,passed=0,0,{},math.huge,nil,0,0
    local bx,by=origin,height
    local vx,vy=0,0
    local limit=release+92
    for t=1,limit do
        world.time,r.frame=t,t+40
        boss.FrameCount=t+20
        if t<start then boss.anim,boss.frame="FullFloat",t
        elseif t<=release+7 then boss.anim,boss.frame="AttackDashStart",t-start+1
        elseif t<=recovery then boss.anim,boss.frame="AttackDash",(t-release-7)%3
        else boss.anim,boss.frame="FullFloat",(t-recovery)%20 end
        local x,y=p.Position.X,p.Position.Y
        local c=ai:tick(Game(),p)
        local v=p.Velocity
        move.step(p,c,r)
        local u,w=c.sx or 0,c.sy or 0
        if p.FireDelay<=0 and (u~=0 or w~=0) then
            local dx,dy=0.54*v.X+0.66*p.Velocity.X,0.54*v.Y+0.66*p.Velocity.Y
            if dx*u<0 then dx=0 end
            if dy*w<0 then dy=0 end
            tears[#tears+1]={x=x,y=y,dx=10*u+dx,dy=10*w+dy,ttl=25}
            shots,p.FireDelay=shots+1,p.MaxFireDelay+1
        end
        p.FireDelay=max(0,p.FireDelay-1)
        if t>=start and t<release then
            vx,vy=-0.85,drift
        elseif t>=release and t<recovery then
            vx=vel
            vy=max(-1.85,min(1.85,vy*0.85+0.007*(y-by)+drift*0.13))
        elseif t>=recovery then
            vx,vy=vx*0.76,vy*0.75
        end
        local a,b=boss.Position.X,boss.Position.Y
        local nx,ny=bx+vx,max(166,min(394,by+vy))
        local dx,dy=vx*sx,ny-by
        -- Score the motion on the exit side only. Never draw a hit
        -- segment straight across the room when the boss wraps around.
        local d=separation(x-a,y-b,p.Position.X-x-dx,p.Position.Y-y-dy)
        gap=min(gap,d-p.Size-boss.Size)
        if gap<0 and not contact then contact=t end
        for i=#tears,1,-1 do
            local z=tears[i]
            local struck=separation(z.x-a,z.y-b,z.dx-dx,z.dy-dy)<boss.Size+5
            z.x,z.y,z.ttl=z.x+z.dx,z.y+z.dy,z.ttl-1
            if struck and a>40 and a<600 then
                hits=hits+1
                if t<release then early=early+1 elseif t<recovery then passed=passed+1 end
                boss.HitPoints=boss.HitPoints-p.Damage
                table.remove(tears,i)
            elseif z.ttl==0 or not move.free(r,z.x,z.y,2) then table.remove(tears,i) end
        end
        if nx>790 then nx=-5.6 end
        bx,by=nx,ny
        boss.Position,boss.Velocity=pos(bx,by),Vector(dx,dy)
        if trace then print(t,boss.anim,boss.frame,x,y,a,b,gap,hits,shots) end
    end
    return {seed=seed,room="5.4014",speed=p.MoveSpeed,phase=release,drift=drift,ticks=limit,
        clear=true,damage=contact and 1 or 0,contact=contact,gap=gap,shots=shots,hits=hits,early=early,passed=passed}
end
