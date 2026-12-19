-- QXSL, room 5.3321. The pursuer responds to the player's new position
-- and lays a fresh trail. A ghost moving along the other side of the
-- room signals a horizontal lane. Its warning is not a confirmed hit.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local min,max,sqrt=math.min,math.max,math.sqrt
local function boss() return true end
local function self(e) return e end

return function(seed,trace,extended)
    local n=seed-1
    local approach,offset=extended=="approach",extended=="offset"
    local state=seed*7919+137
    local function rand()
        state=state*48271%2147483647
        return state/2147483647
    end
    local sx,sy=n%2==0 and 1 or -1,n//2%2==0 and 1 or -1
    local function at(x,y) return Vector(320+sx*(x-320),280+sy*(y-280)) end
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    r.clear,r.kind,l.stage=false,RoomType.ROOM_BOSS,2
    for _,i in ipairs({33,36,37,38,39,48,63,71,86,95,96,97,98,101}) do
        local x,y=i%15,i//15
        r:put(sx==1 and x or 14-x,sy==1 and y or 8-y,GridEntityType.GRID_ROCK,GridCollisionClass.COLLISION_SOLID)
    end
    move.refresh(r)
    local function foe(v,x,y,id)
        local z=fakeEntity(EntityType.ENTITY_GEMINI,0,0)
        z.Variant,z.IsBoss,z.Position,z.Size,z.InitSeed,z.HitPoints=v,boss,at(x,y),13,id,91
        return z
    end
    local x,y,vx,vy,ex,ey,gx,gy=530.4,406.5,1.31,-0.85,410.3,400.7,295,272
    local pace,drag,slide,interval=6,0.5,1.3,6
    p.FireDelay=0
    if n>=4 then
        x,y=512+53*rand(),389+20*rand()
        vx,vy=4*rand()-1,3*rand()-1.8
        ex,ey=x-75-66*rand(),394+11*rand()
        gy,slide=242+45*rand(),0.5+rand()
        pace,drag,interval=4.7+1.7*rand(),0.37+0.28*rand(),5+n%3
        p.MoveSpeed,p.FireDelay=0.85+0.4*rand(),n%11
    end
    if approach then
        -- Earlier in the same passage, before reaching the far side of
        -- the pillar. The first pose is based on the start of the clip.
        x,y,vx,vy,ex,ey,gx,gy=480.83,406.73,3.23,-0.12,346.30,398.91,262.62,252.36
        if n>=4 then
            x,y,vx,vy=406+98*rand(),391+18*rand(),1+2.7*rand(),2.8*rand()-1.4
            ex,ey=x-85-50*rand(),394+11*rand()
            gy=235+40*rand()
        end
    end
    p.Position,p.Velocity=at(x,y),Vector(sx*vx,sy*vy)
    local h,g=foe(2,ex,ey,79),foe(12,gx,gy,91)
    h.Velocity,g.Velocity=Vector(sx*pace*0.88,0),Vector(sx*2.8,sy*slide)
    -- Keep the starting geometry for the sensitivity test. Change the
    -- wall slide order, turn inertia and phase of the next pool.
    local shift=3
    if offset then
        drag=0.3+0.44*rand()
        shift=math.floor(interval*rand())
    end
    local entities={h,g}
    local function pool(i,x,y)
        local z=fakeEntity(EntityType.ENTITY_EFFECT,x,y)
        z.Variant,z.Size,z.InitSeed,z.Scale,z.ToEffect=EffectVariant.CREEP_RED,20,i,1,self
        z.SpawnerType,z.SpawnerVariant=EntityType.ENTITY_GEMINI,2
        entities[#entities+1]=z
    end
    pool(100,h.Position.X-sx*24,h.Position.Y)
    world.p,world.room,world.level,world.paused,world.entities=p,r,l,false,entities
    if type(trace)=="table" then
        trace.start={x=p.Position.X,y=p.Position.Y,hx=h.Position.X,hy=h.Position.Y}
    end
    local pilot=Pilot.new(cfg)
    local body,trail,warning,shots,hit=math.huge,math.huge,math.huge,0,nil
    local limit=type(extended)=="string" and 60 or extended and 36 or 24
    local checkpoints={}
    local warningAt,liveShots=nil,0
    local laser,release,rayGap
    if extended=="pulse" then
        -- Separate stress hypothesis: a short horizontal beam tracks the
        -- ghost. Give the controller no advance notice of the release.
        release=10+math.floor(rand()*34)
        rayGap=math.huge
        laser=fakeEntity(EntityType.ENTITY_LASER,0,0)
        laser.InitSeed,laser.Size,laser.Parent,laser.Variant=200,19,g,1
        laser.SpawnerType,laser.SpawnerVariant=EntityType.ENTITY_GEMINI,12
        laser.ToLaser,laser.IsCircleLaser=self,function() return false end
        laser.GetEndPoint=function() return Vector(sx==1 and 580 or 60,g.Position.Y) end
        laser.AngleDegrees,laser.RotationDelay=sx==1 and 0 or 180,0
    end
    for t=1,limit do
        world.time,r.frame,h.FrameCount,g.FrameCount=3440+t,100+t,100+t,100+t
        local px,py=p.Position.X,p.Position.Y
        local firing=laser and t>=release and t<release+7
        if firing then
            laser.Position,laser.Velocity=g.Position,g.Velocity
            laser.FrameCount,laser.Timeout=t-release,release+7-t
            entities[#entities+1]=laser
        end
        local c=pilot:tick(Game(),p)
        if firing then entities[#entities]=nil end
        move.step(p,c,r)
        if p.FireDelay<=0 and ((c.sx or 0)~=0 or (c.sy or 0)~=0) then
            if not hit then liveShots=liveShots+1 end
            shots,p.FireDelay=shots+1,p.MaxFireDelay+1
        end
        p.FireDelay=max(0,p.FireDelay-1)
        for _,z in ipairs(entities) do
            local u,v=z.Position.X,z.Position.Y
            local dx,dy=z.Velocity.X,z.Velocity.Y
            if z==h then
                local rx,ry=p.Position.X-u,p.Position.Y-v
                local k=(1-drag)*pace/max(1,sqrt(rx*rx+ry*ry))
                dx,dy=drag*dx+k*rx,drag*dy+k*ry
                if offset then
                    if not move.free(r,u,v+dy,z.Size) then dy=0 end
                    if not move.free(r,u+dx,v+dy,z.Size) then dx=0 end
                else
                    if not move.free(r,u+dx,v,z.Size) then dx=0 end
                    if not move.free(r,u+dx,v+dy,z.Size) then dy=0 end
                end
            elseif z==g then
                warning=min(warning,sy*(py-v)-29,sy*(p.Position.Y-v-dy)-29)
                if firing then
                    -- Sweep the point against the translating horizontal
                    -- segment, including the moment before the first input.
                    local x0,x1=sx*(px-u),sx*(p.Position.X-u-dx)
                    local y0,y1=py-v,p.Position.Y-v-dy
                    local fraction=min(1,max(0,-(x0*(x1-x0)+y0*(y1-y0))/max(1e-9,(x1-x0)^2+(y1-y0)^2)))
                    local d=sqrt((x0+fraction*(x1-x0))^2+(y0+fraction*(y1-y0))^2)
                    if x0>=0 then d=min(d,math.abs(y0)) end
                    if x1>=0 then d=min(d,math.abs(y1)) end
                    if y0*y1<=0 and y0~=y1 and x0+y0*(x1-x0)/(y0-y1)>=0 then d=0 end
                    rayGap=min(rayGap,d-laser.Size-p.Size)
                    if rayGap<0 and not hit then hit=t end
                end
            end
            local rx,ry=px-u,py-v
            local ax,ay=p.Position.X-px-dx,p.Position.Y-py-dy
            local f=min(1,max(0,-(rx*ax+ry*ay)/max(1e-9,ax*ax+ay*ay)))
            local d=sqrt((rx+f*ax)^2+(ry+f*ay)^2)-p.Size-z.Size
            if z==g or z==h then body=min(body,d) else trail=min(trail,d) end
            if d<0 and not hit then hit=t end
            z.Position,z.Velocity=Vector(u+dx,v+dy),Vector(dx,dy)
        end
        if (t+shift)%interval==0 then pool(100+t,h.Position.X,h.Position.Y) end
        if warning<0 and not warningAt then warningAt=t end
        if t==24 or t==36 or t==48 then
            checkpoints[t]={gap=min(body,trail,rayGap or math.huge),warning=warning,shots=shots}
        end
        if type(trace)=="table" then
            -- Export frame-end positions only after physics and scoring.
            trace[t]={x=p.Position.X,y=p.Position.Y,hx=h.Position.X,hy=h.Position.Y,
                gx=g.Position.X,gy=g.Position.Y,body=body,trail=trail,warning=warning,
                dropped=(t+shift)%interval==0,firing=not not firing,shots=shots}
        elseif trace then print(t,p.Position.X,p.Position.Y,h.Position.X,h.Position.Y,body,trail,warning) end
    end
    local result={seed=seed,ticks=limit,speed=p.MoveSpeed,pace=pace,rate=drag,room="5.3321",
        clear=true,shots=shots,hits=0,damage=hit and 1 or 0,contact=hit,
        gap=min(body,trail),body=body,trail=trail,warning=warning}
    if limit==60 then
        -- Save prefix outcomes without reporting the horizon to Pilot.
        if laser then
            result.phase,result.rayGap=release,rayGap
            result.gap=min(result.gap,rayGap)
        end
        result.warningAt,result.liveShots=warningAt,liveShots
        for t,point in pairs(checkpoints) do
            result["gap"..t]=point.gap
            result["warning"..t]=point.warning
            result["shots"..t]=point.shots
        end
    end
    return result
end
