-- The wall-side failure in 4LDK 4XZK t2822..2851. Preserve the observed
-- initial inertia, two nearby old pools and all ten landing positions.
-- The horizontal mirror checks that the retreat does not depend on a tie.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local E=EntityType
local splash={{510,319},{511,184},{484,260},{454,240},{496,248},
    {477,254},{491,233},{486,258},{484,170},{495,208}}
local adds={{500,320},{510,320},{520,320},{530,320},{535,319},{521,309},{518,295},
    {520,278},{520,260},{520,241},{528,213},{522,188},{519,166}}
return function(seed,trace)
    local sign=seed%2==1 and 1 or -1
    local function pos(x,y) return Vector(320+sign*(x-320),y) end
    local ai,p,r,l=Pilot.new(cfg),fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.paused=p,r,l,false
    l.stage,r.clear,r.blocks=5,false,{}
    p.Position,p.Velocity=pos(534.4,232.2),Vector(0.8*sign,-2.5)
    local boss=fakeEntity(E.ENTITY_PEEP,410,248)
    boss.Variant,boss.SubType,boss.Size,boss.HitPoints=1,1,27,100
    boss.IsBoss=function() return true end
    boss.TargetPosition=Vector(0,0)
    boss.GetSprite=function(self) return self end
    boss.GetAnimation=function() return "JumpDown" end
    boss.GetFrame=function(self) return self.frame end
    local add=fakeEntity(E.ENTITY_CHARGER,500,320)
    add.HitPoints=20
    local contact
    for t=1,34 do
        world.time,r.frame=2821+t,2821+t
        local left=math.max(0,29-t)
        boss.frame,boss.EntityCollisionClass=t,left>0 and 0 or 4
        boss.Position=pos(498.6-3.18*left,248.6)
        boss.Velocity=Vector(left>0 and sign*3.18 or 0,0)
        world.entities={boss}
        if seed>=3 then
            local index=1+t//3
            local a,b=adds[index],adds[index+1]
            local vx,vy=(b[1]-a[1])/3,(b[2]-a[2])/3
            add.Position=pos(a[1]+vx*(t%3),a[2]+vy*(t%3))
            add.Velocity=Vector(sign*vx,vy)
            world.entities[2]=add
            if (add.Position.X-p.Position.X)^2+(add.Position.Y-p.Position.Y)^2<(add.Size+p.Size)^2 then
                contact=contact or t
            end
        end
        local function pool(x,y,age,radius)
            local h=fakeEntity(E.ENTITY_EFFECT,x,y)
            h.Position,h.Size,h.FrameCount=pos(x,y),age==0 and 1 or radius,age
            h.SpawnerType,h.SpawnerVariant,h.Variant=E.ENTITY_PEEP,1,EffectVariant.CREEP_GREEN
            h.ToEffect,h.Scale=function(self) return self end,1
            world.entities[#world.entities+1]=h
            if age>=1 and (h.Position.X-p.Position.X)^2+(y-p.Position.Y)^2<(radius+p.Size)^2 then
                contact=contact or t
            end
        end
        pool(455,209,65+t,52)
        pool(455,327,137+t,40)
        if t>=29 then
            for _,xy in ipairs(splash) do pool(xy[1],xy[2],t-29,40) end
            if (boss.Position.X-p.Position.X)^2+(249-p.Position.Y)^2<(27+p.Size)^2 then contact=contact or t end
        end
        local c=ai:tick(Game(),p)
        if trace then print(t,p.Position.X,p.Position.Y,c.action,contact) end
        move.step(p,c,r)
    end
    return {seed=seed,speed=1,room="splash-corner",ticks=34,clear=true,damage=contact and 1 or 0,
        contact=contact,shots=0,hits=0}
end
