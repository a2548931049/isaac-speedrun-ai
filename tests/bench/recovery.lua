-- Two landing windows, not a complete fight. The fast case comes from the
-- live console trial at t230..253. The older CGWC jump uses interpolated
-- positions and an estimated add location. Score both paths for the same
-- 36 ticks after contact resumes, even when a tear connects early.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local min,max,floor=math.min,math.max,math.floor
local fastY={286.5,286.8,286.3,284.9,282.9,280.3,277.2,273.6,269.7,265.4,260.9,256.1,
             251.2,246.2,241,235.9,230.8,225.7,220.6,215.6,210.8,206,202.6,197.8}

local function hit(x,y,vx,vy,r)
    local t=min(1,max(0,-(x*vx+y*vy)/max(0.001,vx*vx+vy*vy)))
    return (x+vx*t)^2+(y+vy*t)^2<=r*r
end

return function(seed,trace,leap)
    local n=seed-1
    local fast=n//36%2==1
    local fx,fy=n%2==1,n//2%2==1
    local function pos(x,y) return Vector(fx and 640-x or x,fy and 560-y or y) end
    local function vel(x,y) return Vector(fx and -x or x,fy and -y or y) end
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level=p,r,l
    r.clear,r.kind,l.stage=false,RoomType.ROOM_BOSS,5
    if not fast then
        for _,i in ipairs({36,42,65,69,92,98}) do
            local x,y=i%15,i//15
            r:put(fx and 14-x or x,fy and 8-y or y,GridEntityType.GRID_ROCK,GridCollisionClass.COLLISION_SOLID)
        end
        p.Damage,p.ShotSpeed,p.MaxFireDelay=2.8,1.32,6.3
        p.items[CollectibleType.COLLECTIBLE_20_20]=true
    end
    move.refresh(r)
    local offset=(n//4%3-1)*10
    p.Position=fast and pos(316+offset,208) or pos(282+offset,329)
    p.Velocity=fast and vel(0,-1) or vel(1.6,2.7)
    p.MoveSpeed,p.FireDelay=({0.8,1,1.3})[1+n//12%3],n//72%8
    local ai=Pilot.new(cfg)
    local boss=fakeEntity(EntityType.ENTITY_MONSTRO2,0,0)
    boss.Size,boss.InitSeed,boss.HitPoints,boss.SubType=30,43,500,fast and 1 or 0
    boss.TargetPosition=fast and pos(320,200) or pos(280,320)
    boss.IsBoss=function() return true end
    boss.IsVulnerableEnemy=function(self) return self.ground end
    boss.GetSprite=function(self) return self end
    boss.GetAnimation=function(self) return self.frame<=55 and "JumpDown" or "Walk" end
    boss.GetFrame=function(self) return self.frame end
    local land=fast and 23 or 33
    local function at(t)
        if fast then return pos(317.4+min(2.6,0.12*t),fastY[min(t,#fastY)]) end
        local i=min(#leap,1+(t-1)//3)
        local a,b=leap[i],leap[min(i+1,#leap)]
        local k=(t-1)%3/3
        return pos(a[1]+k*(b[1]-a[1]),a[2]+k*(b[2]-a[2]))
    end
    local foes,tears={boss},{}
    local contact,first,shots,hits=nil,nil,0,0
    local function summon(x,y)
        local e=fakeEntity(EntityType.ENTITY_SUCKER,0,0)
        e.Position,e.Size,e.InitSeed=pos(x,y),12,610+#foes
        foes[#foes+1]=e
    end
    for t=1,land+36 do
        world.time,r.frame,world.entities=t,t+40,foes
        boss.frame=fast and floor(1.5*t) or t+1
        boss.Position=at(t)
        local nextPos=at(t+1)
        boss.Velocity=Vector(nextPos.X-boss.Position.X,nextPos.Y-boss.Position.Y)
        boss.ground=t>=land
        boss.EntityCollisionClass=boss.ground and 4 or EntityCollisionClass.ENTCOLL_NONE
        if t==land+1 then
            -- Only spawn positions are known. Hold adds still in this window.
            if fast then summon(368,221) summon(344,244)
            else summon(320,398) summon(315,348) end
        end
        local x,y,v=p.Position.X,p.Position.Y,p.Velocity
        local c=ai:tick(Game(),p)
        move.step(p,c,r)
        for _,e in ipairs(foes) do
            if e:IsVulnerableEnemy() and hit(x-e.Position.X,y-e.Position.Y,
                p.Position.X-x-e.Velocity.X,p.Position.Y-y-e.Velocity.Y,p.Size+e.Size) then
                contact=contact or t
            end
        end
        local sx,sy=c.sx or 0,c.sy or 0
        if p.FireDelay<=0 and (sx~=0 or sy~=0) then
            -- One centre trajectory per volley, as in the regular clear suite.
            local dx,dy=0.54*v.X+0.66*p.Velocity.X,0.54*v.Y+0.66*p.Velocity.Y
            if dx*sx<0 then dx=0 end
            if dy*sy<0 then dy=0 end
            tears[#tears+1]={x=x,y=y,dx=sx*10*p.ShotSpeed+dx,dy=sy*10*p.ShotSpeed+dy,life=25}
            shots,p.FireDelay=shots+1,p.MaxFireDelay+1
        end
        p.FireDelay=max(0,p.FireDelay-1)
        for i=#tears,1,-1 do
            local b=tears[i]
            local dead=not move.free(r,b.x+b.dx,b.y+b.dy,2)
            if not dead then
                for j=#foes,1,-1 do
                    local e=foes[j]
                    if e:IsVulnerableEnemy() and hit(b.x-e.Position.X,b.y-e.Position.Y,
                        b.dx-e.Velocity.X,b.dy-e.Velocity.Y,e.Size+5) then
                        hits,first,dead=hits+1,first or t,true
                        e.HitPoints=e.HitPoints-p.Damage
                        if e.HitPoints<=0 then table.remove(foes,j) end
                        break
                    end
                end
            end
            b.x,b.y,b.life=b.x+b.dx,b.y+b.dy,b.life-1
            if dead or b.life<=0 then table.remove(tears,i) end
        end
        if trace then print(t,x,y,c.action,sx,sy,first,contact) end
    end
    return {seed=seed,speed=p.MoveSpeed,room=fast and "console" or "5.1069",phase=land,
        loadout=fast and "standard" or "20-20",ticks=first and first-land+1 or 37,simTicks=land+36,
        clear=first~=nil,timeout=not first,damage=contact and 1 or 0,contact=contact,shots=shots,hits=hits}
end
