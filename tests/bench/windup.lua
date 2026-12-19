-- Short reaction tests, not a room simulator. The controller sees the
-- present animation, never when the attack will fire or where it will land.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local E=EntityType
local cos,sin,pi,min,max,sqrt=math.cos,math.sin,math.pi,math.min,math.max,math.sqrt

return function(seed,trace,releaseOffset)
    local n=seed-1
    local which=1+n%3
    local speed=({0.8,1,1.25})[1+n//3%3]
    local angle=n//9%4*pi/2
    local drift=n//36%2==0 and -1.5 or 1.5
    local late=(n//72%3-1)*2
    local retarget=n//216%2==1
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    local x,y=320,280
    local dist=which==2 and 110 or 95
    local bias,scale,scatter=0,1,84
    if n>=432 then
        -- Separate stress set. Vary the actual release independently of the
        -- frame the sprite reports, including oblique runs near a side wall.
        local state=seed*7919+137
        local function rand()
            state=state*48271%2147483647
            return state/2147483647
        end
        x,y=240+160*rand(),268+24*rand()
        speed,angle,drift=0.75+0.65*rand(),2*pi*rand(),7*rand()-3.5
        dist,late,retarget=75+37*rand(),math.floor(9*rand())-4,rand()<0.5
        bias,scale,scatter=0.56*rand()-0.28,0.8+0.34*rand(),68+37*rand()
    end
    -- Stress the release boundary without changing the sprite seen by Pilot
    -- or consuming another draw from the geometry/retargeting sequence.
    if releaseOffset then late=releaseOffset end
    local ox,oy=cos(angle),sin(angle)
    p.Position,p.Velocity,p.MoveSpeed,p.FireDelay=Vector(x+dist*ox,y+dist*oy),Vector(-oy*drift,ox*drift),speed,0
    local actor=fakeEntity(({E.ENTITY_DINGLE,E.ENTITY_DARK_ONE,E.ENTITY_PEEP})[which],x,y)
    actor.GetSprite,actor.IsBoss=function(self) return self end,function() return true end
    actor.GetAnimation=function(self) return self.anim end
    actor.GetFrame=function(self) return self.animFrame end
    actor.TargetPosition,actor.InitSeed=Vector(0,0),270
    actor.Size,actor.HitPoints=({20,20,27})[which],300
    world.p,world.room,world.level,world.entities,world.paused=p,r,l,{actor},false
    r.blocks,r.clear,r.kind={},false,RoomType.ROOM_BOSS
    local pilot=Pilot.new(cfg)
    local contact,gap,shots=nil,math.huge,0
    local release=({28,22,31})[which]+late
    local vx,vy=0,0
    local function checkPath(t,rx,ry,dx,dy,radius)
        local k=min(1,max(0,-(rx*dx+ry*dy)/max(1e-9,dx*dx+dy*dy)))
        gap=min(gap,sqrt((rx+k*dx)^2+(ry+k*dy)^2)-radius-p.Size)
        if gap<0 and not contact then contact=t end
    end
    for t=1,release+10 do
        world.time,r.frame,actor.FrameCount=t,70+t,70+t
        local u,v=p.Position.X,p.Position.Y
        if which==1 then
            actor.anim,actor.animFrame=t<23 and "BeforeSlide" or "Slide",t<23 and min(t,20) or t-22
        else
            actor.anim,actor.animFrame=which==2 and "Charge" or "Attack02",t
        end
        if t==release then
            if retarget then
                local d=max(1,sqrt((u-x)^2+(v-y)^2))
                ox,oy=(u-x)/d,(v-y)/d
            end
            ox,oy=ox*cos(bias)-oy*sin(bias),ox*sin(bias)+oy*cos(bias)
            if which==3 then
                for i=0,3 do
                    local a=i*pi/2
                    local pool=fakeEntity(E.ENTITY_EFFECT,x+scatter*(ox*cos(a)-oy*sin(a)),y+scatter*(oy*cos(a)+ox*sin(a)))
                    pool.Variant,pool.Size,pool.Scale=EffectVariant.CREEP_YELLOW,40,1
                    pool.InitSeed,pool.SpawnerType,pool.SpawnerVariant=300+i,actor.Type,0
                    pool.ToEffect=function(self) return self end
                    world.entities[#world.entities+1]=pool
                end
            else
                local pace=(which==1 and 15 or 17)*scale
                vx,vy=ox*pace,oy*pace
            end
        end
        local ax,ay=actor.Position.X,actor.Position.Y
        if not move.free(r,ax+vx,ay+vy,actor.Size) then vx,vy=0,0 end
        actor.Velocity=Vector(vx,vy)
        local c=pilot:tick(Game(),p)
        if p.FireDelay<=0 and ((c.sx or 0)~=0 or (c.sy or 0)~=0) then
            p.FireDelay,shots=p.MaxFireDelay+1,shots+1
        end
        p.FireDelay=max(0,p.FireDelay-1)
        move.step(p,c,r)
        local dx,dy=p.Position.X-u,p.Position.Y-v
        checkPath(t,u-ax,v-ay,dx-vx,dy-vy,actor.Size)
        actor.Position=Vector(ax+vx,ay+vy)
        for i=2,#world.entities do
            local pool=world.entities[i]
            checkPath(t,u-pool.Position.X,v-pool.Position.Y,dx,dy,pool.Size)
        end
        if trace then print(t,u,v,actor.anim,actor.animFrame,contact) end
    end
    return {seed=seed,ticks=release+10,room=retarget and "late" or "early",variant=actor.Type,
            gap=gap,contact=contact,damage=contact and 1 or 0,clear=true,speed=speed,
            drift=drift,phase=late,shots=shots,hits=0}
end
